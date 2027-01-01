import 'dart:async';
import '../../core/auth/session_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../platform/oauth/oauth_launcher.dart';
import '../commerce/online_payment_support.dart';

enum OrderAction { cancel, payPoints, payBalance, confirm }

class OrderDetailViewModel extends SessionViewModel {
  OrderDetailViewModel(
    this.repository,
    this.orderId,
    super.session, {
    this.oauth,
    this.profiles,
    this.demo = false,
  }) {
    if (demo || isLoggedIn) {
      unawaited(load());
    } else {
      onIdentityChanged();
    }
  }

  final CommerceRepository repository;
  final int orderId;
  final OAuthLauncher? oauth;
  final ProfileRepository? profiles;
  final bool demo;

  ShopOrder? order;
  UserProfile? profile;
  OrderAction? activeAction;
  List<AfterSaleClaim> claims = const [];
  Map<int, MyOrderEvaluation> evaluationsByLineId = const {};
  List<OnlinePaymentChannel> channels = const [];
  OnlinePaymentChannel? selectedChannel;
  bool loading = false,
      busy = false,
      syncingPayment = false,
      awaitingOnlinePayment = false,
      invalid = false;
  String? error;

  String get walletBalanceText {
    final loaded = profile?.balance.trim() ?? '';
    if (loaded.isNotEmpty) return loaded;
    return session.profile?.balance.trim() ?? '';
  }

  String get walletPointsText {
    final loaded = profile?.points.trim() ?? '';
    if (loaded.isNotEmpty) return loaded;
    return session.profile?.points.trim() ?? '';
  }

  bool get hasInsufficientBalance {
    final current = order;
    if (current == null) return false;
    final required = double.tryParse(current.totalAmount.trim());
    final balance = double.tryParse(walletBalanceText);
    if (required == null || balance == null) return false;
    return (balance * 100).round() < (required * 100).round();
  }

  bool get hasInsufficientPoints {
    final current = order;
    if (current == null) return false;
    final points = num.tryParse(walletPointsText);
    if (points == null) return false;
    return points < current.totalPoints;
  }

  MyOrderEvaluation? evaluationForLine(int lineId) =>
      evaluationsByLineId[lineId];

  bool canEvaluateLine(ShopOrderLine line) =>
      order != null &&
      order!.status == OrderStatus.fulfilled &&
      line.productId != null &&
      line.productId! > 0 &&
      !evaluationsByLineId.containsKey(line.id);

  AfterSaleClaim? get activeClaim {
    for (final claim in claims) {
      if (claim.status.isOpen) return claim;
    }
    return null;
  }

  AfterSaleClaim? get latestClaim => claims.isEmpty ? null : claims.first;

  bool get canApplyAfterSale =>
      order != null && order!.canRequestAfterSale && activeClaim == null;
  @override
  void onIdentityChanged() {
    if (demo) return;
    invalid = true;
    order = null;
    profile = null;
    activeAction = null;
    claims = const [];
    evaluationsByLineId = const {};
    channels = const [];
    selectedChannel = null;
    loading = busy = syncingPayment = awaitingOnlinePayment = false;
    error = '登录状态已改变，请返回订单列表';
  }

  void selectChannel(OnlinePaymentChannel channel) {
    if (disposed || invalid || selectedChannel == channel) return;
    if (!channels.contains(channel)) return;
    selectedChannel = channel;
    notifyListeners();
  }

  Future<void> load() async {
    if (disposed || invalid || (!demo && !isLoggedIn) || loading || busy) {
      return;
    }
    final token = ++revision;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final orderFuture = repository.orderDetail(orderId);
      final profileFuture = _fetchBestEffortProfile();
      final claimsFuture = _fetchBestEffortAfterSales();

      final result = await orderFuture;
      if (disposed || token != revision) return;

      final shouldLoadEvaluations = result.status == OrderStatus.fulfilled;
      final shouldLoadChannels = result.canPay && result.isCashPayable && !demo;

      order = result;
      if (!result.canPay) {
        awaitingOnlinePayment = false;
      }
      if (!shouldLoadEvaluations) {
        evaluationsByLineId = const {};
      }
      if (!shouldLoadChannels) {
        channels = const [];
        selectedChannel = null;
      }
      loading = false;
      notifyListeners();
      if (disposed || token != revision) return;

      unawaited(_settleProfile(profileFuture, token));
      unawaited(_settleClaims(claimsFuture, token));
      if (shouldLoadEvaluations) {
        unawaited(_settleEvaluations(_fetchEvaluationsMap(token), token));
      }
      if (shouldLoadChannels) {
        unawaited(_loadChannels(token));
      }
    } catch (e) {
      if (!disposed && token == revision) {
        error = formatUserError(e, fallback: '加载订单详情失败，请稍后重试');
      }
    } finally {
      if (!disposed && token == revision && loading) {
        loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> _settleProfile(
    Future<UserProfile?> profileFuture,
    int token,
  ) async {
    final loadedProfile = await profileFuture;
    if (disposed || token != revision || loadedProfile == null) return;
    profile = loadedProfile;
    notifyListeners();
  }

  Future<void> _settleClaims(
    Future<List<AfterSaleClaim>> claimsFuture,
    int token,
  ) async {
    final loadedClaims = await claimsFuture;
    if (disposed || token != revision) return;
    claims = loadedClaims;
    notifyListeners();
  }

  Future<void> _settleEvaluations(
    Future<Map<int, MyOrderEvaluation>> evaluationsFuture,
    int token,
  ) async {
    final loadedEvaluations = await evaluationsFuture;
    if (disposed || token != revision) return;
    evaluationsByLineId = loadedEvaluations;
    notifyListeners();
  }

  Future<UserProfile?> _fetchBestEffortProfile() async {
    final repo = profiles;
    if (repo == null || !isLoggedIn) return null;
    try {
      return await repo.getMyProfile();
    } catch (_) {
      /* Wallet balance preview is best-effort alongside order details. */
      return null;
    }
  }

  Future<List<AfterSaleClaim>> _fetchBestEffortAfterSales() async {
    try {
      return await repository.orderAfterSales(orderId);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _loadChannels(int token) async {
    try {
      final loaded = await loadOnlinePaymentChannels(
        repository,
        currentSelection: selectedChannel,
      );
      if (disposed || token != revision) return;
      channels = loaded.channels;
      selectedChannel = loaded.selectedChannel;
      notifyListeners();
    } catch (_) {
      if (disposed || token != revision) return;
      channels = const [];
      selectedChannel = null;
      notifyListeners();
    }
  }

  Future<String?> perform(OrderAction action) async {
    final current = order;
    if (disposed ||
        invalid ||
        busy ||
        syncingPayment ||
        loading ||
        !isLoggedIn ||
        current == null) {
      return null;
    }
    final allowed = switch (action) {
      OrderAction.cancel => current.canCancel,
      OrderAction.payPoints => current.canPay && current.isPointsPayable,
      OrderAction.payBalance => current.canPay && current.isCashPayable,
      OrderAction.confirm => current.canConfirmReceipt,
    };
    if (!allowed) return null;
    final token = revision;
    busy = true;
    activeAction = action;
    notifyListeners();
    try {
      final result = await switch (action) {
        OrderAction.cancel => repository.cancelOrder(orderId),
        OrderAction.confirm => repository.confirmReceipt(orderId),
        OrderAction.payPoints ||
        OrderAction.payBalance => repository.payOrderWithWallet(
          orderId,
          usePoints: action == OrderAction.payPoints,
        ),
      };
      if (token != revision) return null;
      order = result;
      if (result.status == OrderStatus.fulfilled) {
        final refreshed = await _fetchEvaluationsMap(token);
        if (token != revision) return null;
        evaluationsByLineId = refreshed;
      }
      if (!result.canPay) {
        awaitingOnlinePayment = false;
      }
      if (action == OrderAction.payPoints || action == OrderAction.payBalance) {
        unawaited(
          refreshSessionProfile(
            profiles: profiles,
            session: session,
            isValid: () => token == revision,
            onSynced: (refreshed) {
              profile = refreshed;
              notifyListeners();
            },
          ),
        );
      }
      return switch (action) {
        OrderAction.cancel => '订单已取消',
        OrderAction.confirm => '已确认收货',
        OrderAction.payPoints => '积分支付成功',
        OrderAction.payBalance => '余额支付成功',
      };
    } catch (e) {
      if (token == revision) {
        error = '${formatUserError(e, fallback: '操作失败')}，请刷新核对订单状态';
        order = null;
      }
      return null;
    } finally {
      if (token == revision) {
        busy = false;
        activeAction = null;
        notifyListeners();
      }
    }
  }

  Future<String?> payOnline([OnlinePaymentChannel? channel]) async {
    final current = order;
    if (disposed ||
        invalid ||
        busy ||
        syncingPayment ||
        loading ||
        !isLoggedIn ||
        current == null ||
        !current.canPay ||
        !current.isCashPayable) {
      return null;
    }
    if (demo) return '离线演示不支持在线支付';
    final chosen = channel ?? selectedChannel;
    if (chosen == null) return '请选择在线支付渠道';
    final launcher = oauth;
    if (launcher == null) return '当前平台暂不支持打开系统浏览器完成在线支付';

    final token = revision;
    busy = true;
    notifyListeners();
    try {
      String? returnTarget;
      try {
        returnTarget = (await launcher.paymentReturnUri()).toString();
      } catch (_) {
        returnTarget = null;
      }
      if (token != revision) return null;
      final initiation = await repository.payOrderOnline(
        orderId,
        channel: chosen,
        returnTarget: returnTarget,
      );
      if (token != revision) return null;
      order = initiation.order;
      if (!initiation.order.canPay) {
        awaitingOnlinePayment = false;
        unawaited(
          refreshSessionProfile(
            profiles: profiles,
            session: session,
            isValid: () => token == revision,
            onSynced: (refreshed) {
              profile = refreshed;
              notifyListeners();
            },
          ),
        );
        return '订单支付状态已更新';
      }
      final launchUri = OAuthLauncher.parseValidHttpsLaunchUrl(
        initiation.launchUrl,
      );
      if (launchUri == null) {
        return '在线支付链接无效，请稍后重试';
      }
      await launcher.openBrowser(launchUri);
      if (token != revision) return null;
      awaitingOnlinePayment = true;
      return '已在系统浏览器中打开${chosen.label}，完成支付后返回应用将自动同步';
    } catch (e) {
      if (token != revision) return null;
      return formatUserError(e, fallback: '发起在线支付失败，请稍后重试');
    } finally {
      if (token == revision) {
        busy = false;
        notifyListeners();
      }
    }
  }

  Future<String?> syncPayment({bool automatic = false}) async {
    final current = order;
    if (disposed ||
        invalid ||
        busy ||
        syncingPayment ||
        loading ||
        !isLoggedIn ||
        current == null ||
        !current.canPay) {
      return null;
    }
    if (demo) return automatic ? null : '离线演示不支持同步支付状态';
    final token = revision;
    syncingPayment = true;
    notifyListeners();
    try {
      final updated = await repository.syncOrderPayment(orderId);
      if (token != revision) return null;
      order = updated;
      if (!updated.canPay) {
        awaitingOnlinePayment = false;
        unawaited(
          refreshSessionProfile(
            profiles: profiles,
            session: session,
            isValid: () => token == revision,
            onSynced: (refreshed) {
              profile = refreshed;
              notifyListeners();
            },
          ),
        );
        return updated.status == OrderStatus.paid
            ? '支付成功，订单状态已更新'
            : '订单状态已更新为${updated.status.label}';
      }
      return automatic ? null : '暂未查询到支付完成记录，请稍后再试';
    } catch (e) {
      if (token != revision) return null;
      return automatic ? null : formatUserError(e, fallback: '同步支付状态失败，请稍后重试');
    } finally {
      if (token == revision) {
        syncingPayment = false;
        notifyListeners();
      }
    }
  }

  Future<Map<int, MyOrderEvaluation>> _fetchEvaluationsMap(int token) async {
    try {
      final rows = await repository.orderEvaluations(orderId);
      if (disposed || token != revision) return evaluationsByLineId;
      return Map.unmodifiable({for (final row in rows) row.orderLineId: row});
    } catch (_) {
      return evaluationsByLineId;
    }
  }

  Future<({MyOrderEvaluation? evaluation, String? error})> submitEvaluation({
    required int lineId,
    required int score,
    String content = '',
    List<String> imageUrls = const [],
    bool anonymous = false,
  }) async {
    final current = order;
    if (disposed ||
        invalid ||
        busy ||
        syncingPayment ||
        loading ||
        (!demo && !isLoggedIn) ||
        current == null ||
        current.status != OrderStatus.fulfilled) {
      return (evaluation: null, error: null);
    }
    final token = revision;
    busy = true;
    notifyListeners();
    try {
      final created = await repository.submitOrderLineEvaluation(
        orderId,
        lineId,
        score: score,
        content: content,
        imageUrls: imageUrls,
        anonymous: anonymous,
      );
      if (token != revision) return (evaluation: null, error: null);
      evaluationsByLineId = Map.unmodifiable({
        ...evaluationsByLineId,
        created.orderLineId: created,
      });
      final refreshed = await _fetchEvaluationsMap(token);
      if (token != revision) return (evaluation: null, error: null);
      if (refreshed.containsKey(created.orderLineId)) {
        evaluationsByLineId = refreshed;
      }
      return (evaluation: created, error: null);
    } catch (e) {
      if (token != revision) return (evaluation: null, error: null);
      return (
        evaluation: null,
        error: formatUserError(e, fallback: '提交评价失败，请稍后重试'),
      );
    } finally {
      if (token == revision) {
        busy = false;
        notifyListeners();
      }
    }
  }
}
