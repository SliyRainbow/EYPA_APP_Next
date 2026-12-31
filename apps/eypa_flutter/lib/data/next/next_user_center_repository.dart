import '../../core/network/api_client.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/user_center_repository.dart';
import 'next_client.dart';
import 'next_enum_codec.dart';
import 'next_cursor_pager.dart';
import 'next_response.dart';
import 'next_smilies.dart';
import 'resource_mapper.dart';

class NextUserCenterRepository implements UserCenterRepository {
  NextUserCenterRepository(this.client);

  final NextClient client;
  final _historyPager = NextCursorPager<ViewHistoryItem>();

  GrowthTask _decodeTask(JsonMap item) => GrowthTask(
    name: plainText(item['name']),
    description: plainText(item['description']),
    rewardExp: number(item['rewardExp']),
    rewardPoints: number(item['rewardPoints']),
    doneCount: number(item['doneCount']),
    totalCount: number(item['totalCount']),
    finished: item['finished'] == true,
  );

  @override
  Future<UserGrowthSummary> growthSummary() async {
    final responses = await Future.wait([
      client.request('GET', '/api/v1/growth/stats', requireLogin: true),
      client.request(
        'GET',
        '/api/v1/growth/signin/calendar',
        requireLogin: true,
      ),
    ]);
    final stats = jsonObject(responses[0]);
    final cal = jsonObject(responses[1]);
    final signedDays = <int>[];
    if (cal['signedDays'] is List) {
      for (final day in cal['signedDays'] as List) {
        final parsed = int.tryParse('$day');
        if (parsed != null && parsed > 0) signedDays.add(parsed);
      }
    }
    return UserGrowthSummary(
      currentLevel: number(stats['currentLevel']),
      currentExp: number(stats['currentExp']),
      nextLevelExp: number(stats['nextLevelExp']),
      expToNextLevel: number(stats['expToNextLevel']),
      dailyTasks: objects(stats['dailyTasks'] ?? []).map(_decodeTask),
      onceTasks: objects(stats['onceTasks'] ?? []).map(_decodeTask),
      calendar: SignInCalendar(
        year: number(cal['year']),
        month: number(cal['month']),
        daysInMonth: number(cal['daysInMonth']),
        todayDay: number(cal['todayDay']),
        firstDayOfWeekMonday: number(cal['firstDayOfWeekMonday']).clamp(1, 7),
        signedToday: cal['signedToday'] == true,
        continueDays: number(cal['continueDays']),
        nextRewardPoints: number(cal['nextRewardPoints']),
        nextRewardExp: number(cal['nextRewardExp']),
        signedDays: signedDays,
      ),
    );
  }

  @override
  Future<SignInReward> signIn() async {
    final result = jsonObject(
      await client.request(
        'POST',
        '/api/v1/growth/signin',
        requireLogin: true,
        body: const {},
      ),
    );
    return SignInReward(
      signInDate: '${result['signInDate'] ?? ''}',
      cycleDay: number(result['cycleDay']),
      rewardPoints: number(result['rewardPoints']),
      rewardExp: number(result['rewardExp']),
      continueDays: number(result['continueDays']),
    );
  }

  @override
  Future<PageSlice<WalletRecord>> walletRecords(
    int page, {
    required WalletRecordType type,
  }) async {
    final wireType = type == WalletRecordType.balance ? 'BALANCE' : 'POINTS';
    return numberedPage(
      await client.request(
        'GET',
        '/api/v1/me/wallet/records',
        requireLogin: true,
        query: {'page': '$page', 'size': '20', 'type': wireType},
      ),
      (item) => _decodeWalletRecord(item, type),
    );
  }

  WalletRecord _decodeWalletRecord(JsonMap item, WalletRecordType fallback) {
    final wireType = '${item['type'] ?? ''}'.toUpperCase();
    final resolvedType = wireType == 'BALANCE'
        ? WalletRecordType.balance
        : wireType == 'POINTS'
        ? WalletRecordType.points
        : fallback;
    final recharge = objectOrEmpty(item['recharge']);
    final hasRecharge = recharge.isNotEmpty;
    final rawAmount = item['amount'];
    final isPending = rawAmount == null && hasRecharge;

    String amountText;
    var isPositive = true;
    if (isPending) {
      amountText = '¥${_formatMoney('${recharge['amount'] ?? '0'}')}';
      isPositive = false;
    } else {
      final raw = '${rawAmount ?? '0'}'.trim();
      final negative = raw.startsWith('-');
      final unsigned = negative || raw.startsWith('+')
          ? raw.substring(1).trim()
          : raw;
      isPositive = !negative;
      if (resolvedType == WalletRecordType.balance) {
        final formatted = _formatMoney(unsigned);
        amountText = negative ? '-¥$formatted' : '+¥$formatted';
      } else {
        final parsedInt =
            int.tryParse(unsigned) ?? double.tryParse(unsigned)?.round() ?? 0;
        amountText = negative ? '-$parsedInt' : '+$parsedInt';
      }
    }

    final rawDesc = plainText(item['description']).trim();
    final description = hasRecharge && rawDesc.isEmpty
        ? '账户余额充值'
        : rawDesc.isEmpty
        ? (resolvedType == WalletRecordType.balance ? '余额变动' : '积分收支')
        : rawDesc;

    String subtitle = '';
    if (hasRecharge) {
      final payNo = '${recharge['payNo'] ?? ''}'.trim();
      final status = _rechargeStatusLabel('${recharge['status'] ?? ''}');
      subtitle = [
        if (payNo.isNotEmpty) '单号 $payNo',
        if (status.isNotEmpty) status,
      ].join(' · ');
    } else {
      final after = '${item['balanceAfter'] ?? ''}'.trim();
      if (after.isNotEmpty && after != 'null') {
        subtitle = resolvedType == WalletRecordType.balance
            ? '结余 ¥${_formatMoney(after)}'
            : '结余 ${_formatPoints(after)} 积分';
      }
    }

    final recordId = '${item['id'] ?? ''}'.trim();
    if (recordId.isEmpty) {
      throw const ApiException('记录标识无效，请稍后重试');
    }

    return WalletRecord(
      id: recordId,
      type: resolvedType,
      amountText: amountText,
      isPositive: isPositive,
      isPending: isPending,
      description: description,
      subtitle: subtitle,
      createdAt: nextTimestamp(item['createTime']),
    );
  }

  static String _formatMoney(String raw) {
    final value = double.tryParse(raw.trim());
    if (value == null || !value.isFinite) return '0.00';
    return value.toStringAsFixed(2);
  }

  static String _formatPoints(String raw) {
    final trimmed = raw.trim();
    final exactInt = int.tryParse(trimmed);
    if (exactInt != null) return '$exactInt';
    final decimal = double.tryParse(trimmed);
    if (decimal != null && decimal.isFinite) return '${decimal.round()}';
    return trimmed;
  }

  static String _rechargeStatusLabel(String status) =>
      switch (status.toUpperCase()) {
        'CREATED' => '待支付确认',
        'PAID' => '已到账',
        'REFUNDED' => '已退款',
        'CLOSED' => '已关闭',
        'FAILED' => '支付失败',
        _ => '',
      };

  @override
  Future<PageSlice<ViewHistoryItem>> history(
    int page, {
    ResourceKind? type,
    String? keyword,
  }) {
    final wireType = type == null ? null : nextContentTypes[type.index];
    final trimmedKeyword = keyword?.trim() ?? '';
    return _historyPager.page(
      '${client.session.generation}:history:${wireType ?? 'ALL'}:$trimmedKeyword',
      page,
      (cursor) async {
        final raw = jsonObject(
          await client.request(
            'GET',
            '/api/v1/me/history',
            requireLogin: true,
            query: {
              'size': '20',
              'cursor': ?cursor,
              'type': ?wireType,
              if (trimmedKeyword.isNotEmpty) 'keyword': trimmedKeyword,
            },
          ),
        );
        return {
          'items': raw['entries'] as List? ?? const [],
          'nextCursor': raw['nextCursor'],
          'hasMore': raw['hasMore'] == true,
        };
      },
      (entry) => ViewHistoryItem(
        viewedAt: nextTimestamp(entry['viewedAt']),
        resource: decodeResource(
          jsonObject(entry['content']),
          client.api.baseUri,
        ),
      ),
    );
  }

  @override
  Future<void> recordHistory(int articleId) async {
    if (!client.session.isLoggedIn || articleId <= 0) return;
    try {
      await client.request(
        'PUT',
        '/api/v1/me/history/$articleId',
        requireLogin: true,
      );
      _historyPager.clear();
    } on ApiException {
      // Best-effort history recording never interrupts reading or playback.
    }
  }

  @override
  Future<void> removeHistoryItem(int articleId) async {
    await client.request(
      'DELETE',
      '/api/v1/me/history/$articleId',
      requireLogin: true,
    );
    _historyPager.clear();
  }

  @override
  Future<void> clearHistory() async {
    await client.request('DELETE', '/api/v1/me/history', requireLogin: true);
    _historyPager.clear();
  }

  @override
  Future<List<DocCategory>> documentCategories() async {
    final list = objects(
      await client.request('GET', '/api/v1/content/documents/categories'),
    );
    return List.unmodifiable([
      for (final item in list)
        DocCategory(
          id: identifier(item['id']),
          slug: '${item['slug'] ?? ''}',
          title: plainText(item['title']),
          description: plainText(item['description']),
        ),
    ]);
  }

  @override
  Future<PageSlice<DocSummary>> documents(
    int page, {
    int? categoryId,
    String? keyword,
  }) async {
    final trimmed = keyword?.trim() ?? '';
    return numberedPage(
      await client.request(
        'GET',
        '/api/v1/content/documents',
        query: {
          'page': '$page',
          'size': '30',
          if (categoryId != null) 'categoryId': '$categoryId',
          if (trimmed.isNotEmpty) 'keyword': trimmed,
        },
      ),
      (item) => DocSummary(
        id: identifier(item['id']),
        categoryId: number(item['categoryId']),
        categoryTitle: plainText(item['categoryTitle']),
        slug: '${item['slug'] ?? ''}',
        title: plainText(item['title']),
        summary: plainText(item['summary']),
        updatedAt: nextTimestamp(item['updatedAt'], includeTime: false),
      ),
    );
  }

  @override
  Future<DocDetail> documentDetail(String slug) async {
    final item = jsonObject(
      await client.request(
        'GET',
        '/api/v1/content/documents/${Uri.encodeComponent(slug.trim())}',
      ),
    );
    return DocDetail(
      id: identifier(item['id']),
      categoryTitle: plainText(item['categoryTitle']),
      slug: '${item['slug'] ?? ''}',
      title: plainText(item['title']),
      summary: plainText(item['summary']),
      bodyHtml: nextExpandHtmlSmilies('${item['bodyHtml'] ?? ''}'),
      updatedAt: nextTimestamp(item['updatedAt'], includeTime: false),
    );
  }

  static String? _nullableAmount(dynamic value) {
    if (value == null) return null;
    final text = '$value'.trim();
    if (text.isEmpty || text == 'null') return null;
    final parsed = double.tryParse(text);
    if (parsed != null && parsed.isFinite) {
      return parsed.toStringAsFixed(2);
    }
    return text;
  }

  static int? _nullablePoints(dynamic value) {
    if (value == null) return null;
    return int.tryParse('$value');
  }

  static String _unavailablePassLabel(String? reason) =>
      switch ((reason ?? '').toUpperCase()) {
        'ALREADY_PERMANENT' => '当前已持有永久通行证',
        'HIGHER_RATING_HELD' => '已持有更高等级通行证',
        'PERMANENT_LOWER_HELD' => '持有永久低档通行证，暂不支持变更',
        'RENEWAL_LIMIT' => '续期时长已达上限',
        'UNDER_AGE' => '登记年龄未满 18 周岁，不可开通成人档',
        'PLAN_RETIRED' => '该套餐已停售',
        _ => reason == null || reason.isEmpty ? '' : '当前不可购买',
      };

  @override
  Future<AccessPassOverview> passOverview() async {
    final raw = jsonObject(
      await client.request('GET', '/api/v1/me/pass', requireLogin: true),
    );
    MyAccessPass? pass;
    if (raw['pass'] is Map) {
      final p = jsonObject(raw['pass']);
      pass = MyAccessPass(
        rating: decodePassRating('${p['rating'] ?? 'TEEN'}'),
        name: plainText(p['name']).trim(),
        grantedAt: nextTimestamp(p['grantedAt']),
        expiresAt: p['expiresAt'] == null
            ? null
            : nextTimestamp(p['expiresAt']),
        active: p['active'] == true,
      );
    }
    final plans = <AccessPassPlan>[];
    for (final item in objects(raw['plans'] ?? const [])) {
      final id = identifier(item['id']);
      final rawReason = item['unavailableReason'] == null
          ? null
          : '${item['unavailableReason']}';
      plans.add(
        AccessPassPlan(
          id: id,
          name: plainText(item['name']).trim(),
          description: plainText(item['description']).trim(),
          rating: decodePassRating('${item['rating'] ?? 'TEEN'}'),
          durationDays: _nullablePoints(item['durationDays']),
          pricePoints: _nullablePoints(item['pricePoints']),
          priceAmount: _nullableAmount(item['priceAmount']),
          ageAttestationRequired: item['ageAttestationRequired'] == true,
          change: decodePassChangeKind(
            item['change'] == null ? null : '${item['change']}',
          ),
          currentExpiresAt: item['currentExpiresAt'] == null
              ? null
              : nextTimestamp(item['currentExpiresAt']),
          resultingExpiresAt: item['resultingExpiresAt'] == null
              ? null
              : nextTimestamp(item['resultingExpiresAt']),
          shortensCurrent: item['shortensCurrent'] == true,
          unavailableReason: rawReason == null
              ? null
              : _unavailablePassLabel(rawReason),
        ),
      );
    }
    return AccessPassOverview(pass: pass, plans: plans);
  }

  WalletPurchaseReceipt _purchaseReceipt(
    JsonMap raw,
    String idField,
    int expectedId,
    WalletPaymentMethod method,
  ) {
    final purchaseNo = '${raw['purchaseNo'] ?? ''}'.trim();
    if (purchaseNo.isEmpty ||
        number(raw[idField]) != expectedId ||
        raw['paymentMethod'] != method.wireValue) {
      throw const ApiException('购买回执不完整，请核对购买记录');
    }
    return WalletPurchaseReceipt(
      purchaseNo: purchaseNo,
      itemOrPlanId: expectedId,
      paymentMethod: method,
      paidPoints: _nullablePoints(raw['paidPoints']),
      paidAmount: _nullableAmount(raw['paidAmount']),
      expiresAt: raw['expiresAt'] == null
          ? null
          : nextTimestamp(raw['expiresAt']),
    );
  }

  @override
  Future<WalletPurchaseReceipt> purchasePass({
    required int planId,
    required WalletPaymentMethod method,
    required String confirmedPrice,
    required bool acceptShorterPass,
    required bool ageAttested,
  }) async {
    final body = <String, Object?>{
      'planId': '$planId',
      'paymentMethod': method.wireValue,
      'confirmedPrice': confirmedPrice,
      'acceptShorterPass': acceptShorterPass,
      'ageAttested': ageAttested,
    };
    return client.purchase<WalletPurchaseReceipt>(
      '/api/v1/me/pass/purchases',
      body,
      (data) => _purchaseReceipt(jsonObject(data), 'planId', planId, method),
    );
  }

  DecorationItem _decodeDecorationItem(JsonMap item) {
    final rawColor = '${item['color'] ?? ''}'.trim().toLowerCase();
    return DecorationItem(
      id: identifier(item['id']),
      kind: decodeDecorationKind('${item['kind'] ?? 'AVATAR_FRAME'}'),
      name: plainText(item['name']).trim(),
      description: plainText(item['description']).trim(),
      imageUrl: '${item['imageUrl'] ?? ''}'.trim(),
      titleText: plainText(item['titleText']).trim(),
      colorHex: RegExp(r'^#[0-9a-f]{6}$').hasMatch(rawColor) ? rawColor : '',
      pricePoints: _nullablePoints(item['pricePoints']),
      priceAmount: _nullableAmount(item['priceAmount']),
      durationDays: _nullablePoints(item['durationDays']),
    );
  }

  EquippedAppearance _decodeAppearance(JsonMap raw) {
    final frame = objectOrEmpty(raw['avatarFrame']);
    final title = objectOrEmpty(raw['title']);
    final rawColor = '${title['color'] ?? ''}'.trim().toLowerCase();
    return EquippedAppearance(
      avatarFrameUrl: '${frame['imageUrl'] ?? ''}'.trim(),
      titleText: plainText(title['text'] ?? title['name']).trim(),
      titleColor: RegExp(r'^#[0-9a-f]{6}$').hasMatch(rawColor) ? rawColor : '',
    );
  }

  @override
  Future<PageSlice<DecorationItem>> decorationShop(
    int page, {
    DecorationKind? kind,
  }) async => numberedPage(
    await client.request(
      'GET',
      '/api/v1/decorations/shop',
      query: {
        'page': '$page',
        'size': '20',
        if (kind != null) 'kind': kind.wireValue,
      },
    ),
    _decodeDecorationItem,
  );

  @override
  Future<List<WardrobeItem>> myWardrobe() async {
    final list = objects(
      await client.request('GET', '/api/v1/me/decorations', requireLogin: true),
    );
    return List.unmodifiable([
      for (final row in list)
        WardrobeItem(
          item: _decodeDecorationItem(jsonObject(row['item'])),
          acquiredAt: nextTimestamp(row['acquiredAt']),
          expiresAt: row['expiresAt'] == null
              ? null
              : nextTimestamp(row['expiresAt']),
          active: row['active'] == true,
          equipped: row['equipped'] == true,
        ),
    ]);
  }

  @override
  Future<WalletPurchaseReceipt> purchaseDecoration({
    required int itemId,
    required WalletPaymentMethod method,
    required String confirmedPrice,
  }) async {
    return client.purchase<WalletPurchaseReceipt>(
      '/api/v1/me/decorations/purchases',
      {
        'itemId': '$itemId',
        'paymentMethod': method.wireValue,
        'confirmedPrice': confirmedPrice,
      },
      (data) => _purchaseReceipt(jsonObject(data), 'itemId', itemId, method),
    );
  }

  @override
  Future<EquippedAppearance> equipDecoration(int itemId) async =>
      _decodeAppearance(
        jsonObject(
          await client.request(
            'PUT',
            '/api/v1/me/decorations/equipped',
            requireLogin: true,
            body: {'itemId': '$itemId'},
          ),
        ),
      );

  @override
  Future<EquippedAppearance> unequipDecoration(DecorationKind kind) async =>
      _decodeAppearance(
        jsonObject(
          await client.request(
            'DELETE',
            '/api/v1/me/decorations/equipped/${kind.wireValue}',
            requireLogin: true,
          ),
        ),
      );

  @override
  void clear() {
    _historyPager.clear();
  }
}
