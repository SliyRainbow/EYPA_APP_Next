import 'dart:convert';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/domain/models/collection_folder.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/next_fixture.dart';

void main() {
  group('NextResourceRepository custom collection folders', () {
    test(
      'supports full folder CRUD, visibility toggle, membership, user folders and collectionId-filtered favorites',
      () async {
        final requests = <String>[];
        final fixture = NextFixture((request) {
          requests.add(
            '${request.method} ${request.url.path}${request.url.hasQuery ? '?${request.url.query}' : ''}',
          );
          if (request.url.path == '/api/v1/collections' &&
              request.method == 'GET') {
            return [
              {
                'id': 10,
                'name': '默认收藏夹',
                'description': null,
                'visibility': 'PUBLIC',
                'isDefault': true,
                'itemCount': 2,
                'createdAt': '2026-06-01T00:00:00Z',
                'updatedAt': '2026-06-01T00:00:00Z',
              },
              {
                'id': 11,
                'name': '私人参考',
                'description': '构图与配色参考',
                'visibility': 'PRIVATE',
                'isDefault': false,
                'itemCount': 1,
                'createdAt': '2026-06-02T00:00:00Z',
                'updatedAt': '2026-06-02T00:00:00Z',
              },
            ];
          }
          if (request.url.path == '/api/v1/collections' &&
              request.method == 'POST') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body, {
              'name': '音乐精选',
              'description': '同人原声',
              'visibility': 'PRIVATE',
            });
            return http.Response(
              jsonEncode({
                'data': {
                  'id': 12,
                  'name': '音乐精选',
                  'description': '同人原声',
                  'visibility': 'PRIVATE',
                  'isDefault': false,
                  'itemCount': 0,
                  'createdAt': '2026-06-03T00:00:00Z',
                  'updatedAt': '2026-06-03T00:00:00Z',
                },
              }),
              201,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          if (request.url.path == '/api/v1/collections/12' &&
              request.method == 'PATCH') {
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body, {
              'name': 'OST 精选',
              'description': '公开歌单',
              'visibility': 'PUBLIC',
            });
            return {
              'id': 12,
              'name': 'OST 精选',
              'description': '公开歌单',
              'visibility': 'PUBLIC',
              'isDefault': false,
              'itemCount': 0,
              'createdAt': '2026-06-03T00:00:00Z',
              'updatedAt': '2026-06-04T00:00:00Z',
            };
          }
          if (request.url.path == '/api/v1/collections/12/articles/42' &&
              request.method == 'PUT') {
            return true;
          }
          if (request.url.path == '/api/v1/collections/articles/42' &&
              request.method == 'GET') {
            return {
              'collected': true,
              'collectionIds': [10, 12],
            };
          }
          if (request.url.path == '/api/v1/collections/12/articles/42' &&
              request.method == 'DELETE') {
            return true;
          }
          if (request.url.path == '/api/v1/collections/12' &&
              request.method == 'DELETE') {
            return true;
          }
          if (request.url.path == '/api/v1/collections/10' &&
              request.method == 'DELETE') {
            return http.Response(
              jsonEncode({'title': '默认收藏夹不可删除', 'detail': '默认收藏夹不可删除'}),
              400,
              headers: {
                'content-type': 'application/problem+json; charset=utf-8',
              },
            );
          }
          if (request.url.path == '/api/v1/users/88/collections' &&
              request.method == 'GET') {
            return [
              {
                'id': 31,
                'name': '公开画集',
                'description': '仅展示公开文件夹',
                'visibility': 'PUBLIC',
                'isDefault': false,
                'itemCount': 3,
                'createdAt': '2026-06-05T00:00:00Z',
                'updatedAt': '2026-06-05T00:00:00Z',
              },
            ];
          }
          if (request.url.path == '/api/v1/collections/users/1/articles' &&
              request.method == 'GET') {
            expect(request.url.queryParameters['collectionId'], '11');
            return {
              'content': [nextCard(42)],
              'last': true,
            };
          }
          if (request.url.path == '/api/v1/collections/users/88/articles' &&
              request.method == 'GET') {
            expect(request.url.queryParameters['collectionId'], '31');
            return {
              'content': [nextCard(77)],
              'last': true,
            };
          }
          throw StateError('Unexpected ${request.method} ${request.url}');
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'secret');
        final repo = NextResourceRepository(fixture.client);

        final mine = await repo.collectionFolders();
        expect(mine, hasLength(2));
        expect(mine.first.isDefault, isTrue);
        expect(mine.first.visibility, CollectionVisibility.publicCollection);
        expect(mine.last.visibility, CollectionVisibility.privateCollection);
        expect(mine.last.description, '构图与配色参考');

        final created = await repo.createCollectionFolder(
          name: '音乐精选',
          description: '同人原声',
          visibility: CollectionVisibility.privateCollection,
        );
        expect(created.id, 12);
        expect(created.visibility, CollectionVisibility.privateCollection);

        final updated = await repo.updateCollectionFolder(
          12,
          name: 'OST 精选',
          description: '公开歌单',
          visibility: CollectionVisibility.publicCollection,
        );
        expect(updated.name, 'OST 精选');
        expect(updated.isPublic, isTrue);

        expect(await repo.addArticleToCollection(12, 42), isTrue);
        final membership = await repo.articleCollectionMembership(42);
        expect(membership.collected, isTrue);
        expect(membership.collectionIds, [10, 12]);

        expect(await repo.removeArticleFromCollection(12, 42), isTrue);
        expect(await repo.deleteCollectionFolder(12), isTrue);
        await expectLater(
          repo.deleteCollectionFolder(10),
          throwsA(isA<ApiException>()),
        );

        final myFiltered = await repo.favorites(1, collectionId: 11);
        expect(myFiltered.items.single.id, 42);

        final otherFolders = await repo.userCollectionFolders(88);
        expect(otherFolders.single.id, 31);
        expect(otherFolders.single.isPublic, isTrue);

        final otherFiltered = await repo.userFavorites(88, 1, collectionId: 31);
        expect(otherFiltered.items.single.id, 77);
      },
    );
  });

  group('DemoResourceRepository custom collection folders', () {
    test(
      'supports seeded demo folders, CRUD, duplicate guard, default delete guard, visibility toggle, and deduplicated/filtered favorites',
      () async {
        final repo = DemoResourceRepository(seedDemoCollections: true);

        final initial = await repo.collectionFolders();
        expect(initial.length, 3);
        expect(initial.first.isDefault, isTrue);

        // Article 1 is in both folder 1 and folder 2, but "All" deduplicates it.
        final allFavs = await repo.favorites(1);
        expect(allFavs.items.map((r) => r.id).toList(), [1, 2, 3, 4, 5]);

        // Public visitor sees only PUBLIC folders and their items (hides folder 3 with items 4 & 5).
        final publicFolders = await repo.userCollectionFolders(1);
        expect(publicFolders.every((f) => f.isPublic), isTrue);
        expect(publicFolders.map((f) => f.id).toList(), [1, 2]);
        final publicAll = await repo.userFavorites(1, 1);
        expect(publicAll.items.map((r) => r.id).toList(), [1, 2, 3]);
        final publicPrivateAttempt = await repo.userFavorites(
          1,
          1,
          collectionId: 3,
        );
        expect(publicPrivateAttempt.items, isEmpty);

        // Create folder & reject case-insensitive duplicate.
        final created = await repo.createCollectionFolder(
          name: 'Reading List',
          description: 'Stories to read',
          visibility: CollectionVisibility.privateCollection,
        );
        expect(created.isPublic, isFalse);
        await expectLater(
          repo.createCollectionFolder(name: 'reading list'),
          throwsA(isA<ApiException>()),
        );

        // Add/remove article & verify membership.
        await repo.addArticleToCollection(created.id, 6);
        final membership = await repo.articleCollectionMembership(6);
        expect(membership.collected, isTrue);
        expect(membership.collectionIds, [created.id]);

        final createdSlice = await repo.favorites(1, collectionId: created.id);
        expect(createdSlice.items.single.id, 6);

        // Rename & toggle visibility to PUBLIC.
        final updated = await repo.updateCollectionFolder(
          created.id,
          name: 'Public Reading',
          visibility: CollectionVisibility.publicCollection,
        );
        expect(updated.name, 'Public Reading');
        expect(updated.isPublic, isTrue);

        // Default folder cannot be deleted.
        await expectLater(
          repo.deleteCollectionFolder(1),
          throwsA(isA<ApiException>()),
        );

        // Custom folder can be deleted and clears its links.
        expect(await repo.deleteCollectionFolder(created.id), isTrue);
        final afterDelete = await repo.articleCollectionMembership(6);
        expect(afterDelete.collected, isFalse);
        expect(afterDelete.collectionIds, isEmpty);
      },
    );
  });
}
