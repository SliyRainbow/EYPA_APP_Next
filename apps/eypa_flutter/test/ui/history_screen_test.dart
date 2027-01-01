import 'dart:async';
import 'package:eypa/app/app_dependencies.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/paged_list.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/recommendation_preferences.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/features/history/history_screen.dart';
import 'package:eypa/features/resources/resource_filter_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/ui_dependencies.dart';

typedef _HistoryCall = ({int page, ResourceKind? type, String? keyword});

class _FakeHistoryRepository extends DemoUserCenterRepository {
  _FakeHistoryRepository(this._entries);

  final List<ViewHistoryItem> _entries;
  final List<_HistoryCall> calls = [];
  final List<int> removedIds = [];
  int clearCalls = 0;
  int pageSize = 20;
  Future<PageSlice<ViewHistoryItem>> Function(
    int page,
    ResourceKind? type,
    String? keyword,
  )?
  onHistory;

  @override
  Future<PageSlice<ViewHistoryItem>> history(
    int page, {
    ResourceKind? type,
    String? keyword,
  }) async {
    calls.add((page: page, type: type, keyword: keyword));
    if (onHistory != null) {
      return onHistory!(page, type, keyword);
    }
    final normalized = keyword?.trim().toLowerCase() ?? '';
    final filtered = _entries.where((entry) {
      if (type != null && entry.resource.kind != type) return false;
      if (normalized.isNotEmpty &&
          !entry.resource.title.toLowerCase().contains(normalized)) {
        return false;
      }
      return true;
    }).toList();
    final start = (page - 1) * pageSize;
    if (start >= filtered.length) {
      return PageSlice(const [], false);
    }
    final end = (start + pageSize).clamp(0, filtered.length);
    return PageSlice(filtered.sublist(start, end), end < filtered.length);
  }

  @override
  Future<void> removeHistoryItem(int articleId) async {
    removedIds.add(articleId);
    _entries.removeWhere((entry) => entry.resource.id == articleId);
  }

  @override
  Future<void> clearHistory() async {
    clearCalls++;
    _entries.clear();
  }
}

ViewHistoryItem _entry(int id, String title, ResourceKind kind) =>
    ViewHistoryItem(
      viewedAt: '2026-12-29 10:${id.toString().padLeft(2, '0')}',
      resource: Resource(
        id: id,
        title: title,
        cover: '',
        author: '作者$id',
        authorId: id,
        avatar: '',
        kind: kind,
      ),
    );

class _FakePrivacyResourceRepository extends DemoResourceRepository {
  _FakePrivacyResourceRepository({
    RecommendationPrivacySettings initial =
        const RecommendationPrivacySettings(),
  }) : current = initial;

  RecommendationPrivacySettings current;
  int loadCalls = 0;
  final List<RecommendationPrivacySettings> updateCalls = [];
  Future<RecommendationPrivacySettings> Function()? onLoad;
  Future<RecommendationPrivacySettings> Function(
    RecommendationPrivacySettings next,
  )?
  onUpdate;

  @override
  Future<RecommendationPrivacySettings> recommendationPrivacy() async {
    loadCalls++;
    if (onLoad != null) {
      return onLoad!();
    }
    return current;
  }

  @override
  Future<RecommendationPrivacySettings> updateRecommendationPrivacy(
    RecommendationPrivacySettings settings,
  ) async {
    updateCalls.add(settings);
    if (onUpdate != null) {
      return onUpdate!(settings);
    }
    current = settings;
    return current;
  }
}

Future<({AppDependencies deps, _FakePrivacyResourceRepository resources})>
_pumpHistory(
  WidgetTester tester,
  _FakeHistoryRepository repo, {
  _FakePrivacyResourceRepository? resources,
  bool loggedIn = true,
  bool settle = true,
}) async {
  final privacyRepo = resources ?? _FakePrivacyResourceRepository();
  final deps = testDependencies(userCenter: repo, resources: privacyRepo);
  addTearDown(deps.dispose);
  if (loggedIn) {
    await deps.session.login('tester', 'password');
  }
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: HistoryScreen(
        key: UniqueKey(),
        repository: repo,
        resources: privacyRepo,
        session: deps.session,
        images: deps.images,
        openResource: (_) {},
        onLogin: () {},
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
  }
  return (deps: deps, resources: privacyRepo);
}

void main() {
  testWidgets(
    'renders media-type filter chips and switches type with pagination reset',
    (tester) async {
      final repo = _FakeHistoryRepository([
        _entry(1, '星光视频第一集', ResourceKind.video),
        _entry(2, '暮光交响曲', ResourceKind.music),
        _entry(3, '小马谷长篇文学', ResourceKind.article),
        _entry(4, '同人插画图集', ResourceKind.gallery),
        _entry(5, '冒险同人游戏', ResourceKind.game),
      ])..pageSize = 2;

      await _pumpHistory(tester, repo);

      // All 6 filter chips are rendered.
      for (final label in const ['全部', '视频', '音乐', '文学', '图集', '游戏']) {
        expect(find.widgetWithText(ChoiceChip, label), findsOneWidget);
      }
      expect(repo.calls.last, (page: 1, type: null, keyword: null));
      expect(find.text('星光视频第一集'), findsOneWidget);
      expect(find.text('暮光交响曲'), findsOneWidget);

      // Load page 2 while unfiltered.
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
      expect(repo.calls.last, (page: 2, type: null, keyword: null));
      expect(find.text('小马谷长篇文学'), findsOneWidget);

      // Switch to 文学 chip: resets pagination to page 1 with ResourceKind.article.
      await tester.tap(find.widgetWithText(ChoiceChip, '文学'));
      await tester.pumpAndSettle();
      expect(repo.calls.last, (
        page: 1,
        type: ResourceKind.article,
        keyword: null,
      ));
      expect(find.text('小马谷长篇文学'), findsOneWidget);
      expect(find.text('星光视频第一集'), findsNothing);

      // Switch back to 全部.
      await tester.tap(find.widgetWithText(ChoiceChip, '全部'));
      await tester.pumpAndSettle();
      expect(repo.calls.last, (page: 1, type: null, keyword: null));
      expect(find.text('星光视频第一集'), findsOneWidget);
    },
  );

  testWidgets(
    'debounces keyword search by 300ms, supports submit, 100-char cap, and clear button',
    (tester) async {
      final repo = _FakeHistoryRepository([
        _entry(1, '星光视频第一集', ResourceKind.video),
        _entry(2, '暮光交响曲', ResourceKind.music),
      ]);

      await _pumpHistory(tester, repo);
      final initialCalls = repo.calls.length;

      final searchField = find.byKey(const ValueKey('history-search-field'));
      await tester.enterText(searchField, '  暮光  ');
      await tester.pump(const Duration(milliseconds: 200));
      // Not yet fired before 300ms debounce.
      expect(repo.calls.length, initialCalls);

      // Fires at 300ms with trimmed keyword.
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pumpAndSettle();
      expect(repo.calls.length, initialCalls + 1);
      expect(repo.calls.last, (page: 1, type: null, keyword: '暮光'));
      expect(find.text('暮光交响曲'), findsOneWidget);
      expect(find.text('星光视频第一集'), findsNothing);

      // Clear button clears search and reloads unfiltered history.
      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pumpAndSettle();
      expect(repo.calls.last, (page: 1, type: null, keyword: null));
      expect(find.text('星光视频第一集'), findsOneWidget);

      // Immediate submit triggers search without waiting 300ms.
      final callsBeforeSubmit = repo.calls.length;
      await tester.enterText(searchField, '星光');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(repo.calls.length, callsBeforeSubmit + 1);
      expect(repo.calls.last, (page: 1, type: null, keyword: '星光'));

      // Enforces 100-character max length.
      final longText = 'a' * 120;
      await tester.enterText(searchField, longText);
      await tester.pump();
      final fieldWidget = tester.widget<TextField>(searchField);
      expect(fieldWidget.controller!.text.length, 100);
      // Let debounce timer complete cleanly before test teardown.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'toggles search clear icon on intermediate keystrokes without rebuilding Scaffold or PagedList',
    (tester) async {
      final repo = _FakeHistoryRepository([
        _entry(1, '星光视频第一集', ResourceKind.video),
        _entry(2, '暮光交响曲', ResourceKind.music),
      ]);

      await _pumpHistory(tester, repo);

      final scaffoldBefore = tester.widget<Scaffold>(find.byType(Scaffold));
      final pagedListBefore = tester.widget<PagedList<ViewHistoryItem>>(
        find.byType(PagedList<ViewHistoryItem>),
      );
      final searchField = find.byKey(const ValueKey('history-search-field'));

      expect(find.byTooltip('清除搜索'), findsNothing);

      // Typing intermediate characters toggles clear icon immediately without
      // rebuilding the screen scaffold or PagedList.
      await tester.enterText(searchField, '暮');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byTooltip('清除搜索'), findsOneWidget);
      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          scaffoldBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<PagedList<ViewHistoryItem>>(
            find.byType(PagedList<ViewHistoryItem>),
          ),
          pagedListBefore,
        ),
        isTrue,
      );

      await tester.enterText(searchField, '暮光');
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byTooltip('清除搜索'), findsOneWidget);
      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          scaffoldBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<PagedList<ViewHistoryItem>>(
            find.byType(PagedList<ViewHistoryItem>),
          ),
          pagedListBefore,
        ),
        isTrue,
      );

      // Clearing before debounce hides clear icon without rebuilding Scaffold or PagedList.
      await tester.tap(find.byTooltip('清除搜索'));
      await tester.pump();
      expect(find.byTooltip('清除搜索'), findsNothing);
      expect(
        identical(
          tester.widget<Scaffold>(find.byType(Scaffold)),
          scaffoldBefore,
        ),
        isTrue,
      );
      expect(
        identical(
          tester.widget<PagedList<ViewHistoryItem>>(
            find.byType(PagedList<ViewHistoryItem>),
          ),
          pagedListBefore,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'shows filtered empty state with reset action and ignores stale responses',
    (tester) async {
      final videoCompleter = Completer<PageSlice<ViewHistoryItem>>();
      final repo = _FakeHistoryRepository([
        _entry(1, '星光视频第一集', ResourceKind.video),
        _entry(2, '暮光交响曲', ResourceKind.music),
      ]);
      repo.onHistory = (page, type, keyword) {
        if (type == ResourceKind.video) {
          return videoCompleter.future;
        }
        if (type == ResourceKind.game) {
          return Future.value(PageSlice(const [], false));
        }
        return Future.value(
          PageSlice([
            _entry(1, '星光视频第一集', ResourceKind.video),
            _entry(2, '暮光交响曲', ResourceKind.music),
          ], false),
        );
      };

      await _pumpHistory(tester, repo);

      // Start slow VIDEO request, then immediately switch to GAME (empty).
      await tester.tap(find.widgetWithText(ChoiceChip, '视频'));
      await tester.pump();
      await tester.tap(find.widgetWithText(ChoiceChip, '游戏'));
      await tester.pumpAndSettle();

      // Filtered empty state with 重置筛选 action is displayed.
      expect(find.text('没有找到符合条件的浏览记录'), findsOneWidget);
      expect(find.text('重置筛选'), findsOneWidget);

      // Complete stale VIDEO response — it must be ignored.
      videoCompleter.complete(
        PageSlice([_entry(1, '星光视频第一集', ResourceKind.video)], false),
      );
      await tester.pumpAndSettle();
      expect(find.text('星光视频第一集'), findsNothing);
      expect(find.text('没有找到符合条件的浏览记录'), findsOneWidget);

      // Tap 重置筛选 to restore unfiltered list.
      await tester.tap(find.text('重置筛选'));
      await tester.pumpAndSettle();
      expect(find.text('星光视频第一集'), findsOneWidget);
      expect(find.text('暮光交响曲'), findsOneWidget);
      expect(repo.calls.last, (page: 1, type: null, keyword: null));
    },
  );

  testWidgets('preserves single-item delete and clear-all while filtered', (
    tester,
  ) async {
    final repo = _FakeHistoryRepository([
      _entry(1, '星光视频第一集', ResourceKind.video),
      _entry(2, '星光视频第二集', ResourceKind.video),
      _entry(3, '暮光交响曲', ResourceKind.music),
    ]);

    await _pumpHistory(tester, repo);

    // Filter to VIDEO.
    await tester.tap(find.widgetWithText(ChoiceChip, '视频'));
    await tester.pumpAndSettle();
    expect(find.text('星光视频第一集'), findsOneWidget);
    expect(find.text('星光视频第二集'), findsOneWidget);
    expect(find.text('暮光交响曲'), findsNothing);

    // Single-item delete refreshes under active VIDEO filter.
    await tester.tap(find.byTooltip('移除记录').first);
    await tester.pumpAndSettle();
    expect(repo.removedIds, [1]);
    expect(repo.calls.last, (page: 1, type: ResourceKind.video, keyword: null));
    expect(find.text('星光视频第一集'), findsNothing);
    expect(find.text('星光视频第二集'), findsOneWidget);

    // Clear-all action works while filtered.
    await tester.tap(find.byTooltip('清空历史'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '清空'));
    await tester.pumpAndSettle();
    expect(repo.clearCalls, 1);
    expect(find.text('星光视频第二集'), findsNothing);
    expect(find.text('没有找到符合条件的浏览记录'), findsOneWidget);
  });

  testWidgets('renders enabled and paused initial states with paused banner', (
    tester,
  ) async {
    final repo = _FakeHistoryRepository([
      _entry(1, '星光视频第一集', ResourceKind.video),
    ]);
    final enabledResources = _FakePrivacyResourceRepository(
      initial: const RecommendationPrivacySettings(
        historyEnabled: true,
        personalizedEnabled: false,
      ),
    );

    await _pumpHistory(tester, repo, resources: enabledResources);

    final enabledSwitch = tester.widget<Switch>(
      find.byKey(const ValueKey('history-pause-switch')),
    );
    expect(enabledSwitch.value, isTrue);
    expect(enabledSwitch.onChanged, isNotNull);
    expect(find.byKey(const ValueKey('history-paused-banner')), findsNothing);

    final pausedResources = _FakePrivacyResourceRepository(
      initial: const RecommendationPrivacySettings(
        historyEnabled: false,
        personalizedEnabled: true,
      ),
    );
    await _pumpHistory(tester, repo, resources: pausedResources);

    final pausedSwitch = tester.widget<Switch>(
      find.byKey(const ValueKey('history-pause-switch')),
    );
    expect(pausedSwitch.value, isFalse);
    expect(pausedSwitch.onChanged, isNotNull);
    expect(find.byKey(const ValueKey('history-paused-banner')), findsOneWidget);
  });

  testWidgets(
    'optimistically toggles historyEnabled while preserving personalizedEnabled and disables switch in flight',
    (tester) async {
      final repo = _FakeHistoryRepository([
        _entry(1, '星光视频第一集', ResourceKind.video),
      ]);
      final saveCompleter = Completer<RecommendationPrivacySettings>();
      final resources = _FakePrivacyResourceRepository(
        initial: const RecommendationPrivacySettings(
          historyEnabled: true,
          personalizedEnabled: false,
        ),
      )..onUpdate = (_) => saveCompleter.future;

      await _pumpHistory(tester, repo, resources: resources);

      await tester.tap(find.byKey(const ValueKey('history-pause-switch')));
      await tester.pump();

      // Optimistically paused and disabled while saving.
      final inFlightSwitch = tester.widget<Switch>(
        find.byKey(const ValueKey('history-pause-switch')),
      );
      expect(inFlightSwitch.value, isFalse);
      expect(inFlightSwitch.onChanged, isNull);
      expect(
        find.byKey(const ValueKey('history-paused-banner')),
        findsOneWidget,
      );
      expect(resources.updateCalls, hasLength(1));
      expect(resources.updateCalls.single.historyEnabled, isFalse);
      expect(resources.updateCalls.single.personalizedEnabled, isFalse);

      saveCompleter.complete(
        const RecommendationPrivacySettings(
          historyEnabled: false,
          personalizedEnabled: false,
        ),
      );
      await tester.pumpAndSettle();

      final settledSwitch = tester.widget<Switch>(
        find.byKey(const ValueKey('history-pause-switch')),
      );
      expect(settledSwitch.value, isFalse);
      expect(settledSwitch.onChanged, isNotNull);
      expect(
        find.byKey(const ValueKey('history-paused-banner')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'rolls back historyEnabled and shows SnackBar when privacy update fails',
    (tester) async {
      final repo = _FakeHistoryRepository([
        _entry(1, '星光视频第一集', ResourceKind.video),
      ]);
      final resources =
          _FakePrivacyResourceRepository(
              initial: const RecommendationPrivacySettings(
                historyEnabled: true,
                personalizedEnabled: false,
              ),
            )
            ..onUpdate = (_) async {
              throw Exception('network down');
            };

      await _pumpHistory(tester, repo, resources: resources);

      await tester.tap(find.byKey(const ValueKey('history-pause-switch')));
      await tester.pumpAndSettle();

      final rolledBackSwitch = tester.widget<Switch>(
        find.byKey(const ValueKey('history-pause-switch')),
      );
      expect(rolledBackSwitch.value, isTrue);
      expect(rolledBackSwitch.onChanged, isNotNull);
      expect(find.byKey(const ValueKey('history-paused-banner')), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
    },
  );

  testWidgets(
    'disables switch and shows retry action when initial privacy fetch fails, then recovers on retry',
    (tester) async {
      final repo = _FakeHistoryRepository([
        _entry(1, '星光视频第一集', ResourceKind.video),
      ]);
      var shouldFail = true;
      final resources = _FakePrivacyResourceRepository()
        ..onLoad = () async {
          if (shouldFail) {
            throw Exception('privacy load failed');
          }
          return const RecommendationPrivacySettings(
            historyEnabled: false,
            personalizedEnabled: true,
          );
        };

      await _pumpHistory(tester, repo, resources: resources);

      final failedSwitch = tester.widget<Switch>(
        find.byKey(const ValueKey('history-pause-switch')),
      );
      expect(failedSwitch.onChanged, isNull);
      expect(
        find.byKey(const ValueKey('history-privacy-retry')),
        findsOneWidget,
      );

      shouldFail = false;
      await tester.tap(find.byKey(const ValueKey('history-privacy-retry')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('history-privacy-retry')), findsNothing);
      final recoveredSwitch = tester.widget<Switch>(
        find.byKey(const ValueKey('history-pause-switch')),
      );
      expect(recoveredSwitch.value, isFalse);
      expect(recoveredSwitch.onChanged, isNotNull);
      expect(
        find.byKey(const ValueKey('history-paused-banner')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'reloads privacy on session changes and ignores stale responses from previous session generation',
    (tester) async {
      final repo = _FakeHistoryRepository([
        _entry(1, '星光视频第一集', ResourceKind.video),
      ]);
      final staleCompleter = Completer<RecommendationPrivacySettings>();
      var callIndex = 0;
      final resources = _FakePrivacyResourceRepository()
        ..onLoad = () {
          callIndex++;
          if (callIndex == 1) {
            return staleCompleter.future;
          }
          return Future.value(
            const RecommendationPrivacySettings(
              historyEnabled: true,
              personalizedEnabled: true,
            ),
          );
        };

      final handle = await _pumpHistory(
        tester,
        repo,
        resources: resources,
        settle: false,
      );
      expect(resources.loadCalls, 1);

      // Logout and login again before first privacy request completes.
      await handle.deps.session.logout();
      await tester.pump();
      await handle.deps.session.login('second', 'password');
      await tester.pumpAndSettle();

      expect(resources.loadCalls, 2);
      expect(find.byKey(const ValueKey('history-paused-banner')), findsNothing);

      // Complete stale request with historyEnabled: false — must be ignored.
      staleCompleter.complete(
        const RecommendationPrivacySettings(
          historyEnabled: false,
          personalizedEnabled: false,
        ),
      );
      await tester.pumpAndSettle();

      final currentSwitch = tester.widget<Switch>(
        find.byKey(const ValueKey('history-pause-switch')),
      );
      expect(currentSwitch.value, isTrue);
      expect(find.byKey(const ValueKey('history-paused-banner')), findsNothing);
    },
  );

  testWidgets(
    'list notifications toggle AppBar clear action without rebuilding privacy card or ResourceFilterBar',
    (tester) async {
      final initialPageCompleter = Completer<PageSlice<ViewHistoryItem>>();
      final entries = [
        _entry(1, '星光视频第一集', ResourceKind.video),
        _entry(2, '暮光交响曲', ResourceKind.music),
      ];
      final repo = _FakeHistoryRepository(entries)..pageSize = 1;
      var firstCall = true;
      repo.onHistory = (page, type, keyword) {
        if (firstCall) {
          firstCall = false;
          return initialPageCompleter.future;
        }
        final start = (page - 1) * repo.pageSize;
        if (start >= entries.length) {
          return Future.value(PageSlice(const [], false));
        }
        final end = (start + repo.pageSize).clamp(0, entries.length);
        return Future.value(
          PageSlice(entries.sublist(start, end), end < entries.length),
        );
      };
      final resources = _FakePrivacyResourceRepository(
        initial: const RecommendationPrivacySettings(
          historyEnabled: false,
          personalizedEnabled: true,
        ),
      );

      await _pumpHistory(tester, repo, resources: resources, settle: false);
      // Let initial privacy fetch settle while history page 1 is still pending.
      await tester.pump();
      await tester.pump();

      expect(find.byTooltip('清空历史'), findsNothing);
      expect(
        find.byKey(const ValueKey('history-paused-banner')),
        findsOneWidget,
      );

      final privacyCardFinder = find
          .ancestor(
            of: find.byKey(const ValueKey('history-pause-switch')),
            matching: find.byType(Container),
          )
          .first;
      final pausedBannerFinder = find.byKey(
        const ValueKey('history-paused-banner'),
      );
      final scaffoldBefore = tester.widget<Scaffold>(find.byType(Scaffold));
      final privacyCardBefore = tester.widget<Container>(privacyCardFinder);
      final pausedBannerBefore = tester.widget<Container>(pausedBannerFinder);
      final filterBarBefore = tester.widget<ResourceFilterBar>(
        find.byType(ResourceFilterBar),
      );
      final pagedListBefore = tester.widget<PagedList<ViewHistoryItem>>(
        find.byType(PagedList<ViewHistoryItem>),
      );

      void expectChromeUnchanged() {
        expect(
          identical(
            tester.widget<Scaffold>(find.byType(Scaffold)),
            scaffoldBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<Container>(privacyCardFinder),
            privacyCardBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<Container>(pausedBannerFinder),
            pausedBannerBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<ResourceFilterBar>(find.byType(ResourceFilterBar)),
            filterBarBefore,
          ),
          isTrue,
        );
        expect(
          identical(
            tester.widget<PagedList<ViewHistoryItem>>(
              find.byType(PagedList<ViewHistoryItem>),
            ),
            pagedListBefore,
          ),
          isTrue,
        );
      }

      // Initial load completes (empty -> non-empty): clear button appears.
      initialPageCompleter.complete(PageSlice([entries.first], true));
      await tester.pumpAndSettle();
      expect(find.text('星光视频第一集'), findsOneWidget);
      expect(find.byTooltip('清空历史'), findsOneWidget);
      expectChromeUnchanged();

      // Pagination adds page 2: clear button stays visible, chrome untouched.
      await tester.tap(find.text('加载更多'));
      await tester.pumpAndSettle();
      expect(find.text('暮光交响曲'), findsOneWidget);
      expect(find.byTooltip('清空历史'), findsOneWidget);
      expectChromeUnchanged();

      // Deleting one item leaves one item: clear button stays visible.
      await tester.tap(find.byTooltip('移除记录').first);
      await tester.pumpAndSettle();
      expect(find.text('星光视频第一集'), findsNothing);
      expect(find.text('暮光交响曲'), findsOneWidget);
      expect(find.byTooltip('清空历史'), findsOneWidget);
      expectChromeUnchanged();

      // Deleting the last item empties the list: clear button disappears.
      await tester.tap(find.byTooltip('移除记录').first);
      await tester.pumpAndSettle();
      expect(find.text('暮光交响曲'), findsNothing);
      expect(find.byTooltip('清空历史'), findsNothing);
      expectChromeUnchanged();
    },
  );
}
