import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/resource_mapper.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/next_fixture.dart';

void main() {
  test('share URLs use canonical website routes, never asset grants', () {
    final routes = {
      'VIDEO': 'video',
      'MUSIC': 'music',
      'GALLERY': 'gallery',
      'GAME': 'games',
      'LITERATURE': 'literature',
    };
    for (final entry in routes.entries) {
      final resource = decodeResource(
        nextCard(123, type: entry.key),
        Uri.parse('https://next.eqmemory.cn/'),
      );
      expect(
        resource.publicUrl.toString(),
        'https://next.eqmemory.cn/${entry.value}/123',
      );
      expect(resource.cover, 'eypa-asset:71');
    }
  });
  test('typed video, gallery and game details preserve ordered sources', () {
    final video = decodeResource({
      ...nextCard(1),
      'content': {
        'kind': 'VIDEO',
        'episodes': [
          {
            'position': 2,
            'title': '后',
            'source': {'id': '42', 'url': '/asset'},
          },
          {
            'position': 1,
            'title': '前',
            'source': {'id': '41', 'url': '/asset'},
          },
        ],
      },
    }, Uri.parse('https://next.example/'));
    expect(video.episodes.map((episode) => episode.url), [
      'eypa-asset:41',
      'eypa-asset:42',
    ]);
    final gallery = decodeResource({
      ...nextCard(2, type: 'GALLERY'),
      'content': {
        'kind': 'GALLERY',
        'images': [
          {
            'position': 0,
            'source': {'id': '51', 'url': '/asset'},
          },
        ],
      },
    }, Uri.parse('https://next.example/'));
    expect(gallery.gallery, ['eypa-asset:51']);
    final game = decodeResource({
      ...nextCard(3, type: 'GAME'),
      'content': {
        'kind': 'GAME',
        'releases': [
          {
            'packages': [
              {
                'fileName': 'game.zip',
                'source': {'id': '61', 'url': '/asset'},
              },
            ],
          },
        ],
      },
    }, Uri.parse('https://next.example/'));
    expect(game.attachments.single.attachmentId, '61');
    expect(game.attachments.single.name, 'game.zip');
  });

  test(
    'gallery images, literature ebook exports and download policy filters map accurately',
    () {
      final gallery = decodeResource({
        ...nextCard(10, type: 'GALLERY'),
        'title': '星光画册',
        'content': {
          'kind': 'GALLERY',
          'images': [
            {
              'position': 1,
              'source': {'id': '81', 'url': '/asset', 'byteSize': 2097152},
            },
            {
              'position': 2,
              'source': {'id': '82', 'url': '/asset', 'byteSize': 1048576},
            },
          ],
        },
        'downloads': {
          'resources': [
            {'assetId': '81', 'policy': 'SIGNIN', 'byteSize': 2097152},
            {'assetId': '82', 'policy': 'DISABLED', 'byteSize': 1048576},
          ],
        },
      }, Uri.parse('https://next.example/'));
      expect(gallery.attachments, hasLength(1));
      expect(gallery.attachments.single.attachmentId, '81');
      expect(gallery.attachments.single.policy, 'SIGNIN');
      expect(gallery.attachments.single.groupLabel, '图集原图');

      final novel = decodeResource({
        ...nextCard(11, type: 'LITERATURE'),
        'title': '坎特洛特纪事',
        'content': {
          'kind': 'LITERATURE',
          'wordCount': 3200,
          'readingMinutes': 8,
          'chapters': [
            {'id': '1', 'title': '第一章', 'position': 1, 'wordCount': 3200},
          ],
        },
        'downloads': {'resources': const [], 'ebookPolicy': 'ALLOW'},
      }, Uri.parse('https://next.example/'));
      expect(novel.attachments.map((e) => e.source), [
        'eypa-ebook:11:EPUB',
        'eypa-ebook:11:TXT',
      ]);
      expect(novel.attachments.first.name, '坎特洛特纪事.epub');
    },
  );

  test('unknown or inconsistent content kinds fail explicitly', () {
    expect(
      () => decodeResource(
        nextCard(1, type: 'UNKNOWN'),
        Uri.parse('https://next.example/'),
      ),
      throwsA(isA<ApiException>()),
    );
    expect(
      () => decodeResource({
        ...nextCard(1),
        'content': {'kind': 'MUSIC'},
      }, Uri.parse('https://next.example/')),
      throwsA(isA<ApiException>()),
    );
  });
}
