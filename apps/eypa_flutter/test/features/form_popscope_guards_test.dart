import 'dart:async';

import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/recommendation_preferences.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/collections/collection_folder_dialog.dart';
import 'package:eypa/features/discover/interest_onboarding_sheet.dart';
import 'package:eypa/features/mall/address_editor_sheet.dart';
import 'package:eypa/features/mall/orders_screen.dart';
import 'package:eypa/features/pass/access_pass_screen.dart';
import 'package:eypa/features/playback/danmaku_overlay.dart';
import 'package:eypa/features/profile/edit_profile_sheet.dart';
import 'package:eypa/features/profile/profile_view_model.dart';
import 'package:eypa/features/resources/collection_picker_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/ui_dependencies.dart';

class _WritableProfileRepository extends DemoProfileRepository {
  @override
  Future<UserProfile> updateMyProfile(UserProfilePatch patch) async {
    final current = await getMyProfile();
    return UserProfile(
      current.id,
      patch.nickname ?? current.name,
      patch.avatar ?? current.avatar,
      patch.banner ?? current.cover,
      patch.bio ?? current.description,
      gender: patch.gender ?? current.gender,
      race: patch.race ?? current.race,
      location: patch.location ?? current.location,
      birthday: patch.birthday ?? current.birthday,
      isCurrentUser: true,
    );
  }
}

class _PointsProfileRepository extends DemoProfileRepository {
  @override
  Future<UserProfile> getMyProfile() async =>
      const UserProfile(1, 'member', '', '', '', points: '200');
}

class _ControlledPassUserCenter extends DemoUserCenterRepository {
  Future<WalletPurchaseReceipt> Function()? onPurchasePass;

  @override
  Future<AccessPassOverview> passOverview() async => AccessPassOverview(
    pass: null,
    plans: const [
      AccessPassPlan(
        id: 1,
        name: '基础通行证月卡',
        description: '积分兑换畅享社区内容',
        rating: PassRating.teen,
        durationDays: 30,
        pricePoints: 100,
        change: PassChangeKind.grant,
      ),
    ],
  );

  @override
  Future<WalletPurchaseReceipt> purchasePass({
    required int planId,
    required WalletPaymentMethod method,
    required String confirmedPrice,
    bool acceptShorterPass = false,
    bool ageAttested = false,
  }) {
    final handler = onPurchasePass;
    if (handler != null) return handler();
    return Future.value(
      WalletPurchaseReceipt(
        purchaseNo: 'PASS-1',
        itemOrPlanId: planId,
        paymentMethod: method,
        paidPoints: 100,
        expiresAt: '2027-01-29',
      ),
    );
  }
}

void main() {
  group('AddressEditorSheet PopScope guard', () {
    testWidgets(
      'dismisses cleanly when untouched, prompts when dirty, and closes without prompt after save',
      (tester) async {
        ShippingAddress? savedResult;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    savedResult = await showModalBottomSheet<ShippingAddress>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      showDragHandle: true,
                      builder: (_) => AddressEditorSheet(
                        onSave: (draft) async => ShippingAddress(
                          id: 42,
                          receiverName: draft.receiverName,
                          receiverPhone: draft.receiverPhone,
                          province: draft.province,
                          city: draft.city,
                          district: draft.district,
                          detail: draft.detail,
                          postalCode: draft.postalCode,
                          defaultAddress: draft.makeDefault,
                        ),
                      ),
                    );
                  },
                  child: const Text('打开地址编辑'),
                ),
              ),
            ),
          ),
        );

        // 1. Clean sheet closes immediately without confirmation dialog.
        await tester.tap(find.text('打开地址编辑'));
        await tester.pumpAndSettle();
        expect(find.byType(AddressEditorSheet), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsNothing);
        expect(find.byType(AddressEditorSheet), findsNothing);

        // 2. Dirty sheet blocks dismissal and prompts; 继续编辑 keeps input; 放弃 closes.
        await tester.tap(find.text('打开地址编辑'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, '收货人姓名'),
          '未保存收件人',
        );
        await tester.pump();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsOneWidget);

        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(find.byType(AddressEditorSheet), findsOneWidget);
        expect(find.text('未保存收件人'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsOneWidget);

        await tester.tap(find.text('放弃'));
        await tester.pumpAndSettle();
        expect(find.byType(AddressEditorSheet), findsNothing);
        expect(savedResult, isNull);

        // 3. Successful save closes without confirmation dialog and returns saved address.
        await tester.tap(find.text('打开地址编辑'));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, '收货人姓名'), '林晚');
        await tester.enterText(
          find.widgetWithText(TextField, '手机号码'),
          '13800138000',
        );
        await tester.enterText(find.widgetWithText(TextField, '省份/直辖市'), '上海市');
        await tester.enterText(find.widgetWithText(TextField, '城市'), '上海市');
        await tester.enterText(
          find.widgetWithText(TextField, '详细街道门牌地址'),
          '张江路 88 号',
        );
        await tester.tap(find.text('保存地址'));
        await tester.pumpAndSettle();

        expect(find.text('放弃未保存的修改？'), findsNothing);
        expect(find.byType(AddressEditorSheet), findsNothing);
        expect(savedResult?.id, 42);
        expect(savedResult?.receiverName, '林晚');
      },
    );
  });

  group('EditProfileSheet PopScope guard', () {
    testWidgets(
      'dismisses cleanly when untouched, prompts when dirty, and saves without discard dialog',
      (tester) async {
        final profiles = _WritableProfileRepository();
        final deps = testDependencies(profiles: profiles);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });
        await deps.session.authorize();
        final model = ProfileViewModel(deps.profiles, deps.session);
        addTearDown(model.dispose);
        await model.load();

        bool? result;
        final initial = model.profile!;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    result = await showModalBottomSheet<bool>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      showDragHandle: true,
                      builder: (_) =>
                          EditProfileSheet(model: model, initial: initial),
                    );
                  },
                  child: const Text('编辑资料'),
                ),
              ),
            ),
          ),
        );

        // 1. Clean dismissal closes immediately.
        await tester.tap(find.text('编辑资料'));
        await tester.pumpAndSettle();
        expect(find.byType(EditProfileSheet), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsNothing);
        expect(find.byType(EditProfileSheet), findsNothing);

        // 2. Dirty edit prompts, 继续编辑 preserves draft, 放弃 discards.
        await tester.tap(find.text('编辑资料'));
        await tester.pumpAndSettle();
        await tester.enterText(find.widgetWithText(TextField, '昵称'), '临时修改昵称');
        await tester.pump();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsOneWidget);

        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(find.byType(EditProfileSheet), findsOneWidget);
        expect(find.text('临时修改昵称'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('放弃'));
        await tester.pumpAndSettle();
        expect(find.byType(EditProfileSheet), findsNothing);
        expect(result, isNull);

        // 3. Saving closes with true and no discard dialog.
        await tester.tap(find.text('编辑资料'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, '个人简介'),
          '新的简介内容',
        );
        await tester.pump();
        final saveBtn = find.text('保存');
        await tester.ensureVisible(saveBtn);
        await tester.tap(saveBtn);
        await tester.pumpAndSettle();

        expect(find.text('放弃未保存的修改？'), findsNothing);
        expect(find.byType(EditProfileSheet), findsNothing);
        expect(result, isTrue);
      },
    );
  });

  group('CollectionFolderDialog PopScope guard', () {
    testWidgets(
      'dismisses cleanly when untouched, prompts when dirty, and returns form result on confirm',
      (tester) async {
        CollectionFolderFormResult? result;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () async {
                    result = await showCollectionFolderDialog(context);
                  },
                  child: const Text('新建收藏夹'),
                ),
              ),
            ),
          ),
        );

        // 1. Clean dialog closes immediately.
        await tester.tap(find.text('新建收藏夹'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);

        // 2. Dirty dialog blocks back and prompts; 继续编辑 keeps text; 放弃 closes.
        await tester.tap(find.text('新建收藏夹'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '未保存收藏夹');
        await tester.pump();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsOneWidget);

        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(find.text('未保存收藏夹'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('放弃'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(result, isNull);

        // 3. Confirming closes without discard prompt and returns result.
        await tester.tap(find.text('新建收藏夹'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '音乐合集');
        await tester.tap(find.text('创建'));
        await tester.pumpAndSettle();

        expect(find.text('放弃未保存的修改？'), findsNothing);
        expect(result?.name, '音乐合集');
        expect(result?.visibility, CollectionVisibility.publicCollection);
      },
    );
  });

  group('CollectionPickerSheet PopScope guard', () {
    testWidgets(
      'dismisses cleanly when not creating, and guards dirty inline create-folder draft',
      (tester) async {
        final repo = DemoResourceRepository();

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showCollectionPickerSheet(
                    context,
                    repository: repo,
                    articleId: 1,
                    onMembershipChanged: (_) {},
                  ),
                  child: const Text('收藏'),
                ),
              ),
            ),
          ),
        );

        // 1. Clean sheet dismisses immediately.
        await tester.tap(find.text('收藏'));
        await tester.pumpAndSettle();
        expect(find.byType(CollectionPickerSheet), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsNothing);
        expect(find.byType(CollectionPickerSheet), findsNothing);

        // 2. Dirty inline create form prompts on back.
        await tester.tap(find.text('收藏'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('collection-picker-new-folder-toggle')),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '未提交的新建夹');
        await tester.pump();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsOneWidget);

        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(find.byType(CollectionPickerSheet), findsOneWidget);
        expect(find.text('未提交的新建夹'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('放弃'));
        await tester.pumpAndSettle();
        expect(find.byType(CollectionPickerSheet), findsNothing);
      },
    );
  });

  group('OrderEvaluationSheet PopScope guard', () {
    testWidgets(
      'dismisses cleanly when untouched and prompts before discarding dirty review draft',
      (tester) async {
        final repo = DemoCommerceRepository();
        final deps = testDependencies(commerce: repo);
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: OrderDetailScreen(
              repository: repo,
              orderId: 1002,
              session: deps.session,
              images: deps.images,
              demo: true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final evaluateBtn = find.byKey(const ValueKey('order-line-evaluate-2'));
        expect(evaluateBtn, findsOneWidget);

        // 1. Clean evaluation sheet closes immediately.
        await tester.tap(evaluateBtn);
        await tester.pumpAndSettle();
        expect(find.text('评价商品'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsNothing);
        expect(find.text('评价商品'), findsNothing);

        // 2. Dirty evaluation sheet blocks dismissal and prompts.
        await tester.tap(evaluateBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('evaluation-star-5')));
        await tester.enterText(
          find.byKey(const ValueKey('evaluation-content-field')),
          '还没发出去的评价草稿',
        );
        await tester.pump();

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('放弃未保存的修改？'), findsOneWidget);

        await tester.tap(find.text('继续编辑'));
        await tester.pumpAndSettle();
        expect(find.text('评价商品'), findsOneWidget);
        expect(find.text('还没发出去的评价草稿'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('放弃'));
        await tester.pumpAndSettle();
        expect(find.text('评价商品'), findsNothing);
      },
    );
  });

  group('PassPurchaseSheet PopScope guard', () {
    testWidgets(
      'displays 确认兑换 label, allows pop when idle, blocks pop while submitting, and re-enables pop after error',
      (tester) async {
        final profiles = _PointsProfileRepository();
        final userCenter = _ControlledPassUserCenter();
        final deps = testDependencies(
          userCenter: userCenter,
          profiles: profiles,
        );
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          deps.dispose();
        });
        await deps.session.authorize();
        deps.session.syncProfile(await profiles.getMyProfile());

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: AccessPassScreen(
              repository: userCenter,
              profiles: profiles,
              session: deps.session,
              onLogin: () {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Open sheet: verify points-only 确认兑换 label and idle PopScope allows pop.
        await tester.tap(find.text('立即开通'));
        await tester.pumpAndSettle();
        final confirmButton = find.byKey(
          const ValueKey('pass-confirm-purchase'),
        );
        expect(confirmButton, findsOneWidget);
        expect(find.text('确认兑换'), findsOneWidget);
        expect(find.text('确认支付'), findsNothing);

        final idleScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(idleScope.canPop, isTrue);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(confirmButton, findsNothing);

        // 2. While purchasePass is in flight, PopScope blocks dismissal.
        final completer = Completer<WalletPurchaseReceipt>();
        userCenter.onPurchasePass = () => completer.future;

        await tester.tap(find.text('立即开通'));
        await tester.pumpAndSettle();
        await tester.tap(confirmButton);
        await tester.pump();

        final inFlightScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(inFlightScope.canPop, isFalse);

        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(confirmButton, findsOneWidget);

        // 3. Once submission settles with an error, PopScope re-enables pop.
        completer.completeError(Exception('network timeout'));
        await tester.pumpAndSettle();

        final settledScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(settledScope.canPop, isTrue);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(confirmButton, findsNothing);
      },
    );
  });

  group('InterestOnboardingSheet PopScope guard', () {
    testWidgets('allows pop when idle and blocks pop while saving or skipping', (
      tester,
    ) async {
      final overview = InterestOverview(
        onboardingPending: true,
        options: const [
          InterestOption(tagId: 1, name: '动画', selected: true),
          InterestOption(tagId: 2, name: '音乐', selected: false),
        ],
      );
      Future<void> Function(List<int>)? onSaveHandler;
      Future<void> Function()? onSkipHandler;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () {
                  showModalBottomSheet<bool>(
                    context: context,
                    isScrollControlled: true,
                    useSafeArea: true,
                    showDragHandle: true,
                    builder: (_) => InterestOnboardingSheet(
                      overview: overview,
                      onSave: (ids) => onSaveHandler!(ids),
                      onSkip: () => onSkipHandler!(),
                    ),
                  );
                },
                child: const Text('打开兴趣引导'),
              ),
            ),
          ),
        ),
      );

      final sheetFinder = find.byKey(
        const ValueKey('interest-onboarding-sheet'),
      );

      // 1. Idle sheet allows pop.
      await tester.tap(find.text('打开兴趣引导'));
      await tester.pumpAndSettle();
      expect(sheetFinder, findsOneWidget);
      final idleScope = tester.widget<PopScope<Object?>>(
        find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
      );
      expect(idleScope.canPop, isTrue);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheetFinder, findsNothing);

      // 2. While onSave is in flight, PopScope blocks pop; after error it allows pop.
      final saveCompleter = Completer<void>();
      onSaveHandler = (_) => saveCompleter.future;

      await tester.tap(find.text('打开兴趣引导'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('onboarding-save-button')));
      await tester.pump();

      final savingScope = tester.widget<PopScope<Object?>>(
        find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
      );
      expect(savingScope.canPop, isFalse);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(sheetFinder, findsOneWidget);

      saveCompleter.completeError(Exception('save failed'));
      await tester.pumpAndSettle();

      final afterErrorScope = tester.widget<PopScope<Object?>>(
        find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
      );
      expect(afterErrorScope.canPop, isTrue);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(sheetFinder, findsNothing);

      // 3. While onSkip is in flight, PopScope blocks pop; on completion sheet pops cleanly.
      final skipCompleter = Completer<void>();
      onSkipHandler = () => skipCompleter.future;

      await tester.tap(find.text('打开兴趣引导'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('onboarding-skip-button')));
      await tester.pump();

      final skippingScope = tester.widget<PopScope<Object?>>(
        find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
      );
      expect(skippingScope.canPop, isFalse);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(sheetFinder, findsOneWidget);

      skipCompleter.complete();
      await tester.pumpAndSettle();
      expect(sheetFinder, findsNothing);
    });
  });

  group('DanmakuComposerSheet PopScope guard', () {
    testWidgets(
      'allows pop when idle, blocks pop while sending, recovers from errors/exceptions, and pops cleanly on success',
      (tester) async {
        Future<bool> Function(VideoDanmakuItem)? onSendHandler;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    showDanmakuComposerSheet(
                      context,
                      currentSeconds: 12.5,
                      onSend: (item) => onSendHandler!(item),
                    );
                  },
                  child: const Text('打开弹幕输入'),
                ),
              ),
            ),
          ),
        );

        final inputFinder = find.byKey(const ValueKey('danmaku-input'));
        final sendButtonFinder = find.widgetWithText(FilledButton, '发送');

        // 1. Idle sheet allows pop.
        await tester.tap(find.text('打开弹幕输入'));
        await tester.pumpAndSettle();
        expect(inputFinder, findsOneWidget);
        final idleScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(idleScope.canPop, isTrue);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(inputFinder, findsNothing);

        // 2. While onSend is in flight, PopScope blocks pop; returning false
        // recovers cleanly, preserves draft text, shows error, and allows pop.
        final falseCompleter = Completer<bool>();
        onSendHandler = (_) => falseCompleter.future;

        await tester.tap(find.text('打开弹幕输入'));
        await tester.pumpAndSettle();
        await tester.enterText(inputFinder, '测试弹幕失败');
        await tester.tap(sendButtonFinder);
        await tester.pump();

        final sendingScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(sendingScope.canPop, isFalse);

        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(inputFinder, findsOneWidget);

        falseCompleter.complete(false);
        await tester.pumpAndSettle();

        expect(find.text('弹幕发送失败，请稍后重试'), findsOneWidget);
        expect(
          tester.widget<TextField>(inputFinder).controller?.text,
          '测试弹幕失败',
        );
        final afterFalseScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(afterFalseScope.canPop, isTrue);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(inputFinder, findsNothing);

        // 3. When onSend throws an unexpected exception, sheet recovers and
        // unlocks PopScope instead of staying permanently stuck.
        final errorCompleter = Completer<bool>();
        onSendHandler = (_) => errorCompleter.future;

        await tester.tap(find.text('打开弹幕输入'));
        await tester.pumpAndSettle();
        await tester.enterText(inputFinder, '测试弹幕异常');
        await tester.tap(sendButtonFinder);
        await tester.pump();

        final throwingScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(throwingScope.canPop, isFalse);

        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(inputFinder, findsOneWidget);

        errorCompleter.completeError(Exception('unexpected network error'));
        await tester.pumpAndSettle();

        expect(find.text('弹幕发送失败，请稍后重试'), findsOneWidget);
        expect(
          tester.widget<TextField>(inputFinder).controller?.text,
          '测试弹幕异常',
        );
        final afterExceptionScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(afterExceptionScope.canPop, isTrue);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(inputFinder, findsNothing);

        // 4. While onSend is in flight, PopScope blocks pop; returning true
        // pops the sheet cleanly on completion.
        final successCompleter = Completer<bool>();
        onSendHandler = (_) => successCompleter.future;

        await tester.tap(find.text('打开弹幕输入'));
        await tester.pumpAndSettle();
        await tester.enterText(inputFinder, '测试弹幕成功');
        await tester.tap(sendButtonFinder);
        await tester.pump();

        final successSendingScope = tester.widget<PopScope<Object?>>(
          find.byWidgetPredicate((widget) => widget is PopScope<Object?>),
        );
        expect(successSendingScope.canPop, isFalse);

        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(inputFinder, findsOneWidget);

        successCompleter.complete(true);
        await tester.pumpAndSettle();
        expect(inputFinder, findsNothing);
      },
    );
  });
}
