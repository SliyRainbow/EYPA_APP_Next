import 'package:flutter/material.dart';
import '../core/paging/paged_list_view_model.dart';
import '../core/utils/error_formatter.dart';
import '../domain/models/commerce.dart';
import '../domain/models/community_post.dart';
import '../domain/models/download_request.dart';
import '../domain/models/message_content.dart';
import '../domain/models/message_summary.dart';
import '../domain/models/moderation.dart';
import '../domain/models/resource.dart';
import '../domain/models/user_center.dart';
import '../domain/repositories/comment_repository.dart';
import '../domain/repositories/profile_repository.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/login_view_model.dart';
import '../features/collections/collections_screen.dart';
import '../features/collections/collections_view_model.dart';
import '../features/comments/comments_sheet.dart';
import '../features/comments/comments_view_model.dart';
import '../features/community/community_detail_screen.dart';
import '../features/community/community_detail_view_model.dart';
import '../features/decorations/decorations_screen.dart';
import '../features/discover/discover_screen.dart';
import '../features/discover/discover_view_model.dart';
import '../features/docs/docs_screen.dart';
import '../features/downloads/download_dialog.dart';
import '../features/downloads/download_view_model.dart';
import '../features/growth/growth_screen.dart';
import '../features/history/history_screen.dart';
import '../features/literature/literature_reader_screen.dart';
import '../features/literature/literature_reader_view_model.dart';
import '../features/mall/address_book_screen.dart';
import '../features/mall/after_sale_apply_screen.dart';
import '../features/mall/after_sale_detail_screen.dart';
import '../features/mall/after_sales_screen.dart';
import '../features/mall/cart_checkout_screen.dart';
import '../features/mall/orders_screen.dart';
import '../features/mall/product_detail_screen.dart';
import '../features/mall/shopfront_screen.dart';
import '../features/messaging/chat_screen.dart';
import '../features/messaging/chat_view_model.dart';
import '../features/messaging/notice_screen.dart';
import '../features/messaging/notice_view_model.dart';
import '../features/moderation/moderation_screen.dart';
import '../features/pass/access_pass_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/profile/profile_view_model.dart';
import '../features/profile/relations_screen.dart';
import '../features/profile/relations_view_model.dart';
import '../features/resources/gallery_screen.dart';
import '../features/resources/resource_detail_screen.dart';
import '../features/resources/resource_detail_view_model.dart';
import '../features/resources/resource_list_screen.dart';
import '../features/settings/account_security_screen.dart';
import '../features/settings/privacy_settings_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/wallet/wallet_screen.dart';
import 'app_dependencies.dart';
import 'moderation_target_link.dart';

/// Compose each route once: rebuilding a route must not recreate its model or
/// platform player. The screen owns and disposes the injected model.
class AppRouter {
  AppRouter(this.dependencies);
  final AppDependencies dependencies;

  Future<void> _push(BuildContext context, Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  Future<void> login(BuildContext context) async {
    if (dependencies.demo) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('离线演示不执行账号操作')));
      return;
    }
    await _push(
      context,
      LoginScreen(model: LoginViewModel(dependencies.session)),
    );
  }

  Future<void> discover(BuildContext context, {String? initialTag}) {
    final model = DiscoverViewModel(
      dependencies.resources,
      community: dependencies.community,
      profiles: dependencies.profiles,
      session: dependencies.session,
      settings: dependencies.settings,
    );
    return _push(
      context,
      Scaffold(
        body: DiscoverScreen(
          model: model,
          images: dependencies.images,
          initialTag: initialTag,
          openResource: (item) => resource(context, item),
          openTopic: (post) => community(context, post),
          openUser: (id) => profile(context, id),
          onLogin: () => login(context),
        ),
      ),
    );
  }

  Future<bool> resource(
    BuildContext context,
    Resource summary, {
    int? initialCommentId,
  }) async {
    final reattached = dependencies.backgroundMusic.takePlayerFor(summary.id);
    final model = ResourceDetailViewModel(
      dependencies.resources,
      summary,
      dependencies.session,
      profiles: dependencies.profiles,
      literature: dependencies.literature,
      settings: dependencies.settings,
      userCenter: dependencies.userCenter,
      videoRoomGateway: dependencies.videoRooms,
      initialDanmakuEnabled: dependencies.settings.defaultDanmakuEnabled,
      initialEpisode: reattached?.episode ?? 0,
    );
    final player =
        reattached?.player ??
        dependencies.createPlayer(music: summary.kind == ResourceKind.music);
    await _push(
      context,
      ResourceDetailScreen(
        model: model,
        sharing: dependencies.sharing,
        mediaSession: dependencies.mediaSession,
        backgroundMusic: dependencies.backgroundMusic,
        settings: dependencies.settings,
        images: dependencies.images,
        player: player,
        reattachedSource: reattached?.source,
        reattachedShuffleOrder: reattached?.shuffleOrder,
        reattachedShuffleCursor: reattached?.shuffleCursor,
        comments: CommentsViewModel(
          dependencies.comments,
          summary.id,
          dependencies.session,
          profiles: dependencies.profiles,
          imagePicker: dependencies.imagePicker,
          articleAuthorId: summary.authorId,
          initialCommentId: initialCommentId,
        ),
        initialCommentId: initialCommentId,
        onAuthor: (id) => profile(context, id),
        onComments: (id) =>
            comments(context, id, articleAuthorId: model.resource.authorId),
        onOpenCommentThread: (id, commentId) => comments(
          context,
          id,
          articleAuthorId: model.resource.authorId,
          initialCommentId: commentId,
        ),
        onLogin: () => login(context),
        onGallery: (sources, index) => gallery(context, sources, index),
        onDownload: (file) => download(context, file),
        onOpenResource: (item) => resource(context, item),
        onOpenTag: (tag) => discover(context, initialTag: tag),
        onOpenChapter: (id, {bool resume = false}) async {
          if (model.disposed ||
              model.loading ||
              model.error != null ||
              !(model.resource.literature?.chapters.any(
                    (item) => item.id == id,
                  ) ??
                  false)) {
            return;
          }
          await chapter(
            context,
            model.resource,
            id,
            initialScrollRatio: resume
                ? model.readingProgress?.scrollRatio
                : null,
            restoreSavedProgress: resume,
          );
          if (!model.disposed) {
            await model.loadReadingProgress(remote: false);
          }
        },
        demo: dependencies.demo,
      ),
    );
    return model.changed;
  }

  Future<void> gallery(BuildContext context, List<String> sources, int index) =>
      _push(
        context,
        GalleryScreen(
          sources: sources,
          images: dependencies.images,
          initialIndex: index,
          onSave: (source) => download(
            context,
            DownloadRequest(
              source: source,
              name: Uri.tryParse(source)?.pathSegments.lastOrNull ?? 'EYPA-图片',
            ),
          ),
        ),
      );

  Future<void> chapter(
    BuildContext context,
    Resource book,
    int id, {
    double? initialScrollRatio,
    bool restoreSavedProgress = false,
  }) async {
    final source = dependencies.literature;
    if (source == null) return;
    await _push(
      context,
      LiteratureReaderScreen(
        model: LiteratureReaderViewModel(
          source,
          book,
          id,
          dependencies.session,
          settings: dependencies.settings,
          initialScrollRatio: initialScrollRatio,
          restoreSavedProgress: restoreSavedProgress,
        ),
        images: dependencies.images,
        settings: dependencies.settings,
        onComments: () =>
            comments(context, book.id, articleAuthorId: book.authorId),
      ),
    );
  }

  Future<void> comments(
    BuildContext context,
    int postId, {
    bool forum = false,
    int articleAuthorId = 0,
    int? initialCommentId,
    bool canAcceptReplies = false,
    Future<void> Function(int replyId)? onAcceptReply,
  }) {
    final model = CommentsViewModel(
      forum ? dependencies.forumComments : dependencies.comments,
      postId,
      dependencies.session,
      profiles: dependencies.profiles,
      imagePicker: dependencies.imagePicker,
      forum: forum,
      articleAuthorId: articleAuthorId,
      initialCommentId: initialCommentId,
      canAcceptReplies: canAcceptReplies,
      onAcceptReply: onAcceptReply,
    );
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => CommentsSheet(
        model: model,
        images: dependencies.images,
        onLogin: () => login(context),
      ),
    );
  }

  Future<bool> community(
    BuildContext context,
    CommunityPost summary, {
    void Function(int id, CommunityPost? updated)? onChanged,
  }) async {
    final owner = dependencies.session.generation;
    final smileyCaps = dependencies.forumComments is CommentCapabilities
        ? (dependencies.forumComments as CommentCapabilities).smileyCategories
        : const <SmileyCategory>[];
    final detailModel = CommunityDetailViewModel(
      dependencies.community,
      summary,
      dependencies.session,
      profiles: dependencies.profiles,
      smileyCategories: List.from(smileyCaps),
      imagePicker: dependencies.imagePicker,
    );
    await _push(
      context,
      CommunityDetailScreen(
        model: detailModel,
        images: dependencies.images,
        onAuthor: (id) => profile(context, id),
        onComments: () => comments(
          context,
          summary.id,
          forum: true,
          canAcceptReplies: detailModel.canAcceptReply,
          onAcceptReply: detailModel.acceptReply,
        ),
        onLogin: () => login(context),
        onOpenTopic: (topic) => community(context, topic, onChanged: onChanged),
        onOpenTag: (tag) => discover(context, initialTag: tag),
      ),
    );
    if (owner != dependencies.session.generation || !detailModel.changed) {
      return false;
    }
    if (detailModel.deleted || detailModel.post != null) {
      onChanged?.call(
        summary.id,
        detailModel.deleted ? null : detailModel.post,
      );
    }
    return true;
  }

  Widget profileView(BuildContext context, {int? userId}) => ProfileScreen(
    model: ProfileViewModel(
      dependencies.profiles,
      dependencies.session,
      userId: userId,
      userCenter: dependencies.userCenter,
      imagePicker: userId == null ? dependencies.imagePicker : null,
      resources: userId != null ? dependencies.resources : null,
      community: userId != null ? dependencies.community : null,
      comments: userId != null ? dependencies.comments : null,
    ),
    images: dependencies.images,
    settings: userId == null ? dependencies.settings : null,
    demo: dependencies.demo,
    onLogin: () => login(context),
    onSettings: () => settings(context),
    onCollections: () => collections(context),
    onHistory: userId == null ? () => history(context) : null,
    onGrowth: userId == null ? () => growth(context) : null,
    onDocs: userId == null ? () => docs(context) : null,
    onPass: userId == null ? () => accessPass(context) : null,
    onDecorations: userId == null ? () => decorations(context) : null,
    onOrders: userId == null ? () => orders(context) : null,
    onAddresses: userId == null ? () => addresses(context) : null,
    onPrivacy: userId == null ? () => privacy(context) : null,
    onModeration: userId == null ? () => moderation(context) : null,
    onWallet: userId == null ? (tab) => wallet(context, initialTab: tab) : null,
    onPosts: (id, name) => authorPosts(context, id, name),
    onUserCollections: (id, name) => userCollections(context, id, name),
    onOpenResource: userId != null ? (item) => resource(context, item) : null,
    onOpenTopic: userId != null ? (post) => community(context, post) : null,
    onOpenShopfront: (storefront) => shopfront(
      context,
      storefront.merchantId,
      initialShop: storefront.shopName.isEmpty
          ? null
          : StorefrontShop(
              id: storefront.merchantId,
              displayName: storefront.shopName,
            ),
    ),
    onRelation: (id, relation) => relations(context, id, relation),
    onChat: (id, name, avatar) => chat(context, id, name, avatar: avatar),
  );

  Future<void> profile(BuildContext context, int userId) =>
      _push(context, profileView(context, userId: userId));

  Future<void> collections(BuildContext context) {
    final model = CollectionsViewModel(
      dependencies.resources,
      dependencies.session,
      community: dependencies.community,
      commerce: dependencies.commerce,
      demo: dependencies.demo,
    );
    return _push(
      context,
      CollectionsScreen(
        model: model,
        images: dependencies.images,
        demo: dependencies.demo,
        onLogin: () => login(context),
        openResource: (item) async {
          final changed = await resource(context, item);
          if (changed && !model.disposed && model.canViewCollections) {
            await model.refreshAll();
          }
        },
        openTopic: (post) async {
          final changed = await community(context, post);
          if (changed && !model.disposed && model.isLoggedIn) {
            await model.topics.refresh();
          }
        },
        openProduct: (item) => product(context, item),
      ),
    );
  }

  Future<void> userCollections(
    BuildContext context,
    int userId,
    String userName,
  ) {
    final model = CollectionsViewModel(
      dependencies.resources,
      dependencies.session,
      ownerId: userId,
      ownerName: userName,
      demo: dependencies.demo,
    );
    return _push(
      context,
      CollectionsScreen(
        model: model,
        images: dependencies.images,
        demo: dependencies.demo,
        onLogin: () => login(context),
        openResource: (item) async {
          final changed = await resource(context, item);
          if (changed && !model.disposed && model.canViewCollections) {
            await model.refreshAll();
          }
        },
      ),
    );
  }

  Future<void> history(BuildContext context) => _push(
    context,
    HistoryScreen(
      repository: dependencies.userCenter,
      resources: dependencies.resources,
      session: dependencies.session,
      images: dependencies.images,
      demo: dependencies.demo,
      onLogin: () => login(context),
      openResource: (item) => resource(context, item),
    ),
  );

  Future<void> growth(BuildContext context) => _push(
    context,
    GrowthScreen(
      repository: dependencies.userCenter,
      profiles: dependencies.profiles,
      session: dependencies.session,
      demo: dependencies.demo,
      onLogin: () => login(context),
    ),
  );

  Future<void> wallet(
    BuildContext context, {
    WalletRecordType initialTab = WalletRecordType.points,
  }) => _push(
    context,
    WalletScreen(
      repository: dependencies.userCenter,
      session: dependencies.session,
      commerce: dependencies.commerce,
      profiles: dependencies.profiles,
      oauth: dependencies.oauth,
      initialTab: initialTab,
      demo: dependencies.demo,
      onLogin: () => login(context),
    ),
  );

  Future<void> docs(BuildContext context) => _push(
    context,
    DocsScreen(
      repository: dependencies.userCenter,
      images: dependencies.images,
    ),
  );

  Future<void> authorPosts(BuildContext context, int id, String name) => _push(
    context,
    ResourceListScreen(
      title: '$name的作品',
      model: PagedListViewModel(
        (page) => dependencies.resources.authorPosts(id, page),
        (item) => item.id,
      ),
      images: dependencies.images,
      onOpen: (item) => resource(context, item),
    ),
  );

  Future<void> relations(
    BuildContext context,
    int userId,
    UserRelation relation,
  ) => _push(
    context,
    RelationsScreen(
      model: RelationsViewModel(
        dependencies.profiles,
        userId,
        relation,
        dependencies.session,
      ),
      images: dependencies.images,
      onProfile: (id) => profile(context, id),
    ),
  );

  Future<void> chat(
    BuildContext context,
    int userId,
    String name, {
    String avatar = '',
    ShopContactOrder? orderContext,
    String? shopName,
  }) => _push(
    context,
    ChatScreen(
      model: ChatViewModel(
        dependencies.messages,
        userId,
        dependencies.session,
        profiles: dependencies.profiles,
        avatar: avatar,
      ),
      title: name,
      images: dependencies.images,
      profiles: dependencies.profiles,
      demo: dependencies.demo,
      imagePicker: dependencies.imagePicker,
      orderContext: orderContext,
      shopName: shopName,
    ),
  );

  Future<void> _openShopContactChat(
    BuildContext context,
    ShopContactTarget target,
  ) => chat(
    context,
    target.userId,
    target.displayName.isNotEmpty
        ? target.displayName
        : (target.shopName.isNotEmpty ? target.shopName : '店铺客服'),
    avatar: target.avatarUrl,
    orderContext: target.order,
    shopName: target.shopName,
  );

  Future<void> notice(BuildContext context, MessageSummary message) {
    VoidCallback? openTarget;
    final targetId = message.targetId;
    if (message.targetKind == NotificationTargetKind.moderation) {
      final initialTab = message.targetSection == 'sanctions' ? 1 : 0;
      openTarget = () => moderation(context, initialTab: initialTab);
    } else if (targetId != null && targetId > 0) {
      openTarget = switch (message.targetKind) {
        NotificationTargetKind.article => () => resource(
          context,
          Resource(
            id: targetId,
            title: message.title,
            cover: '',
            author: '',
            authorId: 0,
            avatar: '',
            kind: message.targetResourceKind,
          ),
          initialCommentId: message.targetCommentId,
        ),
        NotificationTargetKind.topic => () => community(
          context,
          CommunityPost(
            id: targetId,
            title: message.title,
            author: '',
            avatar: '',
            body: '',
            plate: '',
            date: '',
          ),
        ),
        NotificationTargetKind.order => () => orderDetail(context, targetId),
        NotificationTargetKind.afterSale => () => afterSaleDetail(
          context,
          targetId,
        ),
        NotificationTargetKind.moderation => () => moderation(context),
        NotificationTargetKind.none => null,
      };
    }
    return _push(
      context,
      NoticeScreen(
        model: NoticeViewModel(message, dependencies.session),
        images: dependencies.images,
        onOpenTarget: openTarget,
      ),
    );
  }

  Future<void> moderation(BuildContext context, {int initialTab = 0}) => _push(
    context,
    ModerationScreen(
      profiles: dependencies.profiles,
      session: dependencies.session,
      onLogin: () => login(context),
      onOpenTarget: (report) => _openModerationTarget(context, report),
      initialTab: initialTab,
      demo: dependencies.demo,
    ),
  );

  Future<void> _openModerationTarget(
    BuildContext context,
    MyModerationReport report,
  ) async {
    final target = parseModerationReportTarget(report);
    if (target == null) return;
    switch (target) {
      case ModerationResourceTarget():
        await resource(
          context,
          Resource(
            id: target.resourceId,
            title: report.targetExcerpt,
            cover: '',
            author: '',
            authorId: 0,
            avatar: '',
            kind: target.kind,
          ),
          initialCommentId: target.commentId,
        );
      case ModerationCommunityTopicTarget():
        await community(
          context,
          CommunityPost(
            id: target.topicId,
            title: report.targetExcerpt,
            author: '',
            avatar: '',
            body: '',
            plate: '',
            date: '',
          ),
        );
      case ModerationUserProfileTarget():
        await profile(context, target.userId);
      case ModerationWebFallbackTarget():
        if (dependencies.demo) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('离线演示不支持打开外部网页目标')));
          return;
        }
        final launcher = dependencies.oauth;
        final uri = resolveSafeModerationWebUri(
          dependencies.api.baseUri,
          target.path,
        );
        if (launcher == null || uri == null) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('当前无法打开该目标链接')));
          return;
        }
        try {
          await launcher.openBrowser(uri);
        } catch (exception) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  formatUserError(exception, fallback: '无法打开目标页面，请稍后重试'),
                ),
              ),
            );
          }
        }
    }
  }

  Future<void> accountSecurity(BuildContext context) => _push(
    context,
    AccountSecurityScreen(
      accounts: dependencies.session.accounts,
      session: dependencies.session,
      onLogin: () => login(context),
    ),
  );

  Future<void> privacy(BuildContext context) => _push(
    context,
    PrivacySettingsScreen(
      profiles: dependencies.profiles,
      resources: dependencies.resources,
      session: dependencies.session,
      images: dependencies.images,
      onLogin: () => login(context),
    ),
  );

  Future<void> accessPass(BuildContext context) => _push(
    context,
    AccessPassScreen(
      repository: dependencies.userCenter,
      profiles: dependencies.profiles,
      session: dependencies.session,
      onLogin: () => login(context),
      onOpenGrowth: () => growth(context),
      demo: dependencies.demo,
    ),
  );

  Future<void> decorations(BuildContext context) => _push(
    context,
    DecorationsScreen(
      repository: dependencies.userCenter,
      profiles: dependencies.profiles,
      session: dependencies.session,
      images: dependencies.images,
      onLogin: () => login(context),
      onOpenGrowth: () => growth(context),
      demo: dependencies.demo,
    ),
  );

  Future<void> product(BuildContext context, StorefrontProduct summary) =>
      _push(
        context,
        ProductDetailScreen(
          repository: dependencies.commerce,
          summary: summary,
          session: dependencies.session,
          images: dependencies.images,
          createPlayer: dependencies.createPlayer,
          demo: dependencies.demo,
          onLogin: () => login(context),
          onOpenCart: () => cart(context),
          onGallery: (sources, index) => gallery(context, sources, index),
          onContactSeller: (userId, name, avatar) =>
              chat(context, userId, name, avatar: avatar),
          onOpenShop: (merchantId, {shop, offers}) => shopfront(
            context,
            merchantId,
            initialShop: shop,
            initialOffers: offers,
          ),
          onBuyNow: (sku, quantity) =>
              checkout(context, items: [(skuId: sku.id, quantity: quantity)]),
          onBuyNowWithDisplay: (sku, quantity, displayItem) => checkout(
            context,
            items: [(skuId: sku.id, quantity: quantity)],
            displayItems: [displayItem],
          ),
        ),
      );

  Future<void> shopfront(
    BuildContext context,
    int merchantId, {
    StorefrontShop? initialShop,
    ShopOffers? initialOffers,
  }) => _push(
    context,
    ShopfrontScreen(
      model: ShopfrontViewModel(
        dependencies.commerce,
        merchantId: merchantId,
        session: dependencies.session,
        initialShop: initialShop,
        initialOffers: initialOffers,
        demo: dependencies.demo,
      ),
      images: dependencies.images,
      onOpenProduct: (item) => product(context, item),
      onLogin: () => login(context),
      onContactSeller: (userId, name, avatar) =>
          chat(context, userId, name, avatar: avatar),
    ),
  );

  Future<void> addresses(BuildContext context) => _push(
    context,
    AddressBookScreen(
      repository: dependencies.commerce,
      session: dependencies.session,
      demo: dependencies.demo,
      onLogin: () => login(context),
    ),
  );

  Future<void> cart(BuildContext context) => _push(
    context,
    CartScreen(
      repository: dependencies.commerce,
      session: dependencies.session,
      images: dependencies.images,
      demo: dependencies.demo,
      onLogin: () => login(context),
      onCheckoutCart: (cartItemIds) =>
          checkout(context, cartItemIds: cartItemIds),
      onCheckout: (cartItemIds, displayItems) => checkout(
        context,
        cartItemIds: cartItemIds,
        displayItems: displayItems,
      ),
      onOpenProduct: (summary) => product(context, summary),
    ),
  );

  Future<void> checkout(
    BuildContext context, {
    List<({int skuId, int quantity})>? items,
    List<int>? cartItemIds,
    List<CheckoutItemDisplay>? displayItems,
  }) async {
    final session = dependencies.session;
    final owner = session.generation;
    final receipts = await Navigator.of(context).push<List<CheckoutReceipt>>(
      MaterialPageRoute(
        builder: (routeContext) => CheckoutScreen(
          repository: dependencies.commerce,
          session: session,
          items: items,
          cartItemIds: cartItemIds,
          displayItems: displayItems,
          images: dependencies.images,
          onReviewOrders: () => orders(routeContext),
          onManageAddresses: () => addresses(routeContext),
          onOrderCreated: (rows) => Navigator.of(routeContext).pop(rows),
        ),
      ),
    );
    if (!context.mounted ||
        owner != session.generation ||
        receipts == null ||
        receipts.isEmpty) {
      return;
    }
    if (receipts.length == 1) {
      await orderDetail(context, receipts.single.id);
    } else {
      await _push(
        context,
        CheckoutResultsScreen(
          receipts: receipts,
          session: session,
          generation: owner,
          onOpen: (id) => orderDetail(context, id),
          repository: dependencies.commerce,
          oauth: dependencies.oauth,
          profiles: dependencies.profiles,
          demo: dependencies.demo,
        ),
      );
    }
  }

  Future<void> orders(BuildContext context) => _push(
    context,
    OrdersScreen(
      repository: dependencies.commerce,
      session: dependencies.session,
      images: dependencies.images,
      demo: dependencies.demo,
      onLogin: () => login(context),
      onOpenOrder: (orderId) => orderDetail(context, orderId),
      onOpenAfterSales: () => afterSales(context),
    ),
  );

  Future<void> orderDetail(BuildContext context, int orderId) => _push(
    context,
    OrderDetailScreen(
      repository: dependencies.commerce,
      orderId: orderId,
      session: dependencies.session,
      oauth: dependencies.oauth,
      profiles: dependencies.profiles,
      imagePicker: dependencies.imagePicker,
      images: dependencies.images,
      demo: dependencies.demo,
      onApplyAfterSale: (order) => applyAfterSale(context, order),
      onOpenAfterSale: (afterSaleId) => afterSaleDetail(context, afterSaleId),
      onOpenProduct: (summary) => product(context, summary),
      onOpenShop: (merchantId) => shopfront(context, merchantId),
      onContactShop: (target) => _openShopContactChat(context, target),
    ),
  );

  Future<void> afterSales(BuildContext context) => _push(
    context,
    AfterSalesScreen(
      repository: dependencies.commerce,
      session: dependencies.session,
      demo: dependencies.demo,
      onLogin: () => login(context),
      onOpenDetail: (afterSaleId) => afterSaleDetail(context, afterSaleId),
    ),
  );

  Future<AfterSaleClaim?> applyAfterSale(
    BuildContext context,
    ShopOrder order,
  ) => Navigator.of(context).push<AfterSaleClaim>(
    MaterialPageRoute(
      builder: (_) => AfterSaleApplyScreen(
        repository: dependencies.commerce,
        order: order,
        session: dependencies.session,
        imagePicker: dependencies.imagePicker,
        images: dependencies.images,
        demo: dependencies.demo,
      ),
    ),
  );

  Future<void> afterSaleDetail(BuildContext context, int afterSaleId) => _push(
    context,
    AfterSaleDetailScreen(
      repository: dependencies.commerce,
      afterSaleId: afterSaleId,
      session: dependencies.session,
      images: dependencies.images,
      imagePicker: dependencies.imagePicker,
      demo: dependencies.demo,
      onGallery: (sources, index) => gallery(context, sources, index),
      onContactShop: (target) => _openShopContactChat(context, target),
    ),
  );

  Future<void> download(BuildContext context, DownloadRequest resource) async {
    final service = dependencies.downloads;
    if (service == null || dependencies.demo) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('离线演示不执行文件下载')));
      return;
    }
    final model = DownloadViewModel(service, resource);
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => DownloadDialog(model: model),
    );
  }

  Future<void> settings(BuildContext context) => _push(
    context,
    SettingsScreen(
      themeMode: () => dependencies.settings.themeMode,
      changes: dependencies.settings,
      onThemeChanged: dependencies.settings.setThemeMode,
      settings: dependencies.settings,
      session: dependencies.session,
      onSecurity: () => accountSecurity(context),
      onPrivacy: () => privacy(context),
      onModeration: () => moderation(context),
      onDocs: () => docs(context),
      cacheBytes: () => dependencies.images.encodedBytes,
      onClearCache: dependencies.clearCaches,
    ),
  );
}
