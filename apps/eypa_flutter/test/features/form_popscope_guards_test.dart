import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/design_system/app_theme.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:eypa/domain/models/commerce.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/features/collections/collection_folder_dialog.dart';
import 'package:eypa/features/mall/address_editor_sheet.dart';
import 'package:eypa/features/mall/orders_screen.dart';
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
}
