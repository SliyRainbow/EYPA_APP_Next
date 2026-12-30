import 'dart:async';
import 'dart:typed_data';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/core/utils/error_formatter.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/design_system/components/state_panel.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/community_post.dart';
import 'package:eypa/domain/models/message_content.dart';
import 'package:eypa/domain/models/message_summary.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/repositories/message_repository.dart';
import 'package:eypa/features/community/topic_composer_screen.dart';
import 'package:eypa/features/mall/after_sale_apply_screen.dart';
import 'package:eypa/features/mall/mall_screen.dart';
import 'package:eypa/features/messaging/chat_screen.dart';
import 'package:eypa/features/messaging/chat_view_model.dart';
import 'package:eypa/features/messaging/smiley_picker.dart';
import 'package:eypa/platform/images/image_picker_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _FlakyMallRepository extends DemoCommerceRepository {
  bool failCategories = false;
  bool failDiscovery = false;
  bool failProducts = false;
  int categoriesCalls = 0;
  int discoveryCalls = 0;
  Completer<List<ProductCategory>>? categoriesGate;

  @override
  Future<List<ProductCategory>> categories() async {
    categoriesCalls++;
    if (categoriesGate != null) {
      return categoriesGate!.future;
    }
    if (failCategories) {
      throw const ApiException('分类加载失败');
    }
    return const [
      ProductCategory(id: 1, slug: 'badges', displayName: '徽章周边'),
      ProductCategory(id: 2, slug: 'plush', displayName: '毛绒玩偶'),
    ];
  }

  @override
  Future<StorefrontDiscovery> discovery() async {
    discoveryCalls++;
    if (failDiscovery) {
      throw const ApiException('活动加载失败');
    }
    return super.discovery();
  }

  @override
  Future<PageSlice<StorefrontProduct>> products(
    int page, {
    int? categoryId,
    String? merchantId,
    String? keyword,
    StorefrontSort sort = StorefrontSort.latest,
    StorefrontCurrencyType? currencyType,
    String? minPrice,
    String? maxPrice,
    bool inStockOnly = false,
  }) async {
    if (failProducts) {
      throw const ApiException('商品加载失败');
    }
    return super.products(
      page,
      categoryId: categoryId,
      merchantId: merchantId,
      keyword: keyword,
      sort: sort,
      currencyType: currencyType,
      minPrice: minPrice,
      maxPrice: maxPrice,
      inStockOnly: inStockOnly,
    );
  }
}

class _FlakyChatRepository extends DemoMessageRepository
    implements ConversationReadRepository {
  bool failFirstPage = false;
  bool failSecondPage = false;
  bool firstPageHasMore = false;
  int markReadCalls = 0;
  int conversationCalls = 0;

  @override
  Future<PageSlice<ChatMessage>> conversation(int userId, int page) async {
    conversationCalls++;
    if (page == 1 && failFirstPage) {
      throw const ApiException('私信历史加载失败');
    }
    if (page == 2 && failSecondPage) {
      throw const ApiException('更早消息加载失败');
    }
    if (page == 1) {
      return PageSlice([
        const ChatMessage(10, '你好，这是一条测试消息', '刚刚', isMe: false, isRead: false),
      ], firstPageHasMore);
    }
    return PageSlice([
      const ChatMessage(9, '更早的一条历史消息', '昨天', isMe: false, isRead: true),
    ], false);
  }

  @override
  Future<void> markConversationRead(int userId) async {
    markReadCalls++;
  }
}

class _FailingAfterSaleCommerceRepository extends DemoCommerceRepository {
  bool failUpload = false;
  bool failSubmit = false;

  @override
  Future<AfterSaleEvidence> uploadAfterSaleEvidence(
    UploadableImage image,
  ) async {
    if (failUpload) {
      throw StateError('raw upload socket broken');
    }
    return super.uploadAfterSaleEvidence(image);
  }

  @override
  Future<AfterSaleClaim> applyAfterSale({
    required int orderId,
    required AfterSaleType type,
    required String reason,
    List<int> evidenceAssetIds = const [],
  }) async {
    if (failSubmit) {
      throw const FormatException('unexpected json payload');
    }
    return super.applyAfterSale(
      orderId: orderId,
      type: type,
      reason: reason,
      evidenceAssetIds: evidenceAssetIds,
    );
  }
}

class _OnePixelPicker implements ImagePickerService {
  static final Uint8List _png = Uint8List.fromList(const [
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
    0x00,
    0x00,
    0x00,
    0x0D,
    0x49,
    0x48,
    0x44,
    0x52,
    0x00,
    0x00,
    0x00,
    0x01,
    0x00,
    0x00,
    0x00,
    0x01,
    0x08,
    0x02,
    0x00,
    0x00,
    0x00,
    0x90,
    0x77,
    0x53,
    0xDE,
    0x00,
    0x00,
    0x00,
    0x0C,
    0x49,
    0x44,
    0x41,
    0x54,
    0x08,
    0xD7,
    0x63,
    0xB8,
    0x9B,
    0xEE,
    0x1F,
    0x00,
    0x03,
    0x5F,
    0x01,
    0xA8,
    0x7C,
    0x1E,
    0x4D,
    0x1B,
    0x00,
    0x00,
    0x00,
    0x00,
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ]);

  @override
  Future<UploadableImage?> pickEvidenceImage() async => UploadableImage(
    bytes: _png,
    fileName: 'evidence.png',
    mimeType: 'image/png',
  );

  @override
  Future<UploadableImage?> pickProfileImage(ProfileImageSlot slot) async =>
      null;

  @override
  Future<UploadableImage?> pickGalleryImage() => pickEvidenceImage();
}

void main() {
  group('formatUserError', () {
    test('returns ApiException message and localized fallback for others', () {
      expect(formatUserError(const ApiException('服务器繁忙')), '服务器繁忙');
      expect(
        formatUserError(const ApiException('   '), fallback: '请重试'),
        '请重试',
      );
      expect(
        formatUserError(StateError('Bad state: boom'), fallback: '发布失败，请稍后重试'),
        '发布失败，请稍后重试',
      );
      expect(
        formatUserError(const FormatException('Unexpected character')),
        '操作失败，请稍后重试',
      );
    });
  });

  group('MallViewModel & MallScreen metadata recovery', () {
    test(
      'retries failed categories without losing discovery and coalesces concurrent calls',
      () async {
        final repo = _FlakyMallRepository()..failCategories = true;
        final model = MallViewModel(repo);
        addTearDown(model.dispose);

        await model.loadMetadata();
        expect(model.rootCategories, isEmpty);
        expect(model.discovery.arrivals, isNotEmpty);
        expect(repo.categoriesCalls, 1);
        expect(repo.discoveryCalls, 1);

        // Concurrent loadMetadata calls coalesce via in-flight guard.
        repo.failCategories = false;
        repo.categoriesGate = Completer<List<ProductCategory>>();
        final first = model.loadMetadata();
        final second = model.loadMetadata();
        expect(repo.categoriesCalls, 2);
        expect(repo.discoveryCalls, 1);
        repo.categoriesGate!.complete(const [
          ProductCategory(id: 1, slug: 'badges', displayName: '徽章周边'),
        ]);
        await Future.wait([first, second]);

        expect(model.rootCategories.map((c) => c.displayName), ['徽章周边']);
        expect(model.discovery.arrivals, isNotEmpty);
        expect(repo.discoveryCalls, 1);
      },
    );

    testWidgets(
      'MallScreen reloads failed metadata on error StatePanel retry and pull-to-refresh while preserving products on refresh failure',
      (tester) async {
        final repo = _FlakyMallRepository()
          ..failCategories = true
          ..failProducts = true;
        final deps = testDependencies(commerce: repo);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });
        final model = MallViewModel(repo, session: deps.session);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: MallScreen(
              model: model,
              images: deps.images,
              onOpenProduct: (_) {},
              onOpenCart: () {},
              onOpenOrders: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(StatePanel), findsOneWidget);
        expect(find.text('徽章周边'), findsNothing);

        // Recover products while categories still fails -> error StatePanel retry loads products.
        repo.failProducts = false;
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();
        expect(model.items, isNotEmpty);
        expect(find.text('徽章周边'), findsNothing);

        // Pull-to-refresh recovers categories even if products refresh fails (preserving existing rows).
        repo.failCategories = false;
        repo.failProducts = true;
        final refresh = tester.widget<RefreshIndicator>(
          find.byType(RefreshIndicator),
        );
        await refresh.onRefresh();
        await tester.pumpAndSettle();

        expect(find.text('徽章周边'), findsOneWidget);
        expect(model.items, isNotEmpty);
      },
    );
  });

  group('ChatScreen StatePanel retry', () {
    testWidgets(
      'initial load error shows StatePanel with active retry even when hasMore is false, and retry invokes initialize and marks read',
      (tester) async {
        final repo = _FlakyChatRepository()..failFirstPage = true;
        final deps = testDependencies(messages: repo);
        await deps.session.login('tester', 'pw');
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });
        final model = ChatViewModel(repo, 2, deps.session);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ChatScreen(model: model, title: '星野', images: deps.images),
          ),
        );
        await tester.pumpAndSettle();

        // Force hasMore = false to verify retry stays active whenever error != null.
        model.messages.hasMore = false;
        model.messages.notifyListeners();
        await tester.pump();

        expect(find.byType(StatePanel), findsOneWidget);
        expect(find.text('私信历史加载失败'), findsOneWidget);
        expect(model.initialized, isFalse);
        expect(repo.markReadCalls, 0);

        repo.failFirstPage = false;
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();

        expect(model.initialized, isTrue);
        expect(repo.markReadCalls, 1);
        expect(find.text('你好，这是一条测试消息'), findsOneWidget);
      },
    );

    testWidgets(
      'older history page load error after initialization shows StatePanel and retries loadNext',
      (tester) async {
        final repo = _FlakyChatRepository()
          ..firstPageHasMore = true
          ..failSecondPage = true;
        final deps = testDependencies(messages: repo);
        await deps.session.login('tester', 'pw');
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });
        final model = ChatViewModel(repo, 2, deps.session);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ChatScreen(model: model, title: '星野', images: deps.images),
          ),
        );
        await tester.pumpAndSettle();
        expect(model.initialized, isTrue);

        // Trigger loading page 2, which fails.
        await tester.tap(find.text('加载更早消息'));
        await tester.pumpAndSettle();

        expect(find.byType(StatePanel), findsOneWidget);
        expect(find.text('更早消息加载失败'), findsOneWidget);

        repo.failSecondPage = false;
        await tester.tap(find.text('重试'));
        await tester.pumpAndSettle();

        expect(find.text('更早的一条历史消息'), findsOneWidget);
      },
    );
  });

  group('TopicComposerScreen PopScope & friendly errors', () {
    const boards = [
      ForumBoard(
        id: 1,
        slug: 'general',
        name: '综合讨论',
        description: '',
        canPost: true,
      ),
    ];
    const smileyCategories = [
      SmileyCategory('经典', [
        Smiley(
          '[g=经典/aini.gif]',
          'assets/smilies/classic/aini.gif',
          'aini.gif',
        ),
      ]),
    ];

    testWidgets(
      'pops immediately when clean, closes smiley picker first, and prompts before discarding dirty draft',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => const TopicComposerScreen(
                        boards: boards,
                        smileyCategories: smileyCategories,
                      ),
                    ),
                  ),
                  child: const Text('发帖'),
                ),
              ),
            ),
          ),
        );

        // 1. Clean form pops immediately.
        await tester.tap(find.text('发帖'));
        await tester.pumpAndSettle();
        expect(find.byType(TopicComposerScreen), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(TopicComposerScreen), findsNothing);

        // 2. Open smiley picker closes first on back.
        await tester.tap(find.text('发帖'));
        await tester.pumpAndSettle();
        final smileyBtn = find.text('插入表情');
        await tester.scrollUntilVisible(
          smileyBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(smileyBtn);
        await tester.pumpAndSettle();
        expect(find.byType(SmileyPicker), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(SmileyPicker), findsNothing);
        expect(find.byType(TopicComposerScreen), findsOneWidget);
        expect(find.text('放弃当前编辑？'), findsNothing);

        // 3. Dirty draft prompts confirmation dialog; cancelling keeps editing, confirming pops.
        await tester.enterText(
          find.byKey(const ValueKey('topic-title-input')),
          '未保存的标题',
        );
        await tester.pump();

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('放弃当前编辑？'), findsOneWidget);

        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(find.byType(TopicComposerScreen), findsOneWidget);
        expect(find.text('未保存的标题'), findsOneWidget);

        await tester.pageBack();
        await tester.pumpAndSettle();
        await tester.tap(find.text('放弃'));
        await tester.pumpAndSettle();
        expect(find.byType(TopicComposerScreen), findsNothing);
      },
    );

    testWidgets(
      'formats unexpected publish errors cleanly while preserving all draft fields',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: TopicComposerScreen(
              boards: boards,
              onSubmit: (_) async => throw StateError('raw dart stack leak'),
            ),
          ),
        );

        await tester.enterText(
          find.byKey(const ValueKey('topic-title-input')),
          '暮光音乐讨论',
        );
        await tester.enterText(
          find.byKey(const ValueKey('topic-body-input')),
          '这是保留下来的正文内容',
        );
        await tester.tap(find.text('发布'));
        await tester.pumpAndSettle();

        expect(find.text('发布失败，请稍后重试'), findsOneWidget);
        expect(find.textContaining('Bad state'), findsNothing);
        expect(find.textContaining('raw dart stack leak'), findsNothing);
        expect(find.text('暮光音乐讨论'), findsOneWidget);
        expect(find.text('这是保留下来的正文内容'), findsOneWidget);
      },
    );
  });

  group('AfterSaleApplyScreen PopScope & friendly errors', () {
    testWidgets(
      'prompts before discarding dirty after-sale form and formats unexpected errors cleanly',
      (tester) async {
        final repo = _FailingAfterSaleCommerceRepository()..failSubmit = true;
        final deps = testDependencies(commerce: repo);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });
        final order = await repo.orderDetail(1003);

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => AfterSaleApplyScreen(
                        repository: repo,
                        order: order,
                        session: deps.session,
                        imagePicker: _OnePixelPicker(),
                        images: deps.images,
                        demo: true,
                      ),
                    ),
                  ),
                  child: const Text('去售后'),
                ),
              ),
            ),
          ),
        );

        // Clean form pops immediately.
        await tester.tap(find.text('去售后'));
        await tester.pumpAndSettle();
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.byType(AfterSaleApplyScreen), findsNothing);

        // Dirty form shows discard confirmation and friendly error on unexpected failure.
        await tester.tap(find.text('去售后'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '外包装破损');
        await tester.pump();

        // Unexpected FormatException shows friendly snackbar instead of raw Dart error.
        final submitBtn = find.text('提交售后申请');
        await tester.scrollUntilVisible(
          submitBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(submitBtn);
        await tester.pumpAndSettle();
        expect(find.text('提交售后申请失败，请稍后重试'), findsOneWidget);
        expect(find.textContaining('FormatException'), findsNothing);

        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('放弃售后申请？'), findsOneWidget);

        await tester.tap(find.text('放弃'));
        await tester.pumpAndSettle();
        expect(find.byType(AfterSaleApplyScreen), findsNothing);
      },
    );
  });
}
