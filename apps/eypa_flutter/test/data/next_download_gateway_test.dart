import 'dart:convert';
import 'package:eypa/data/next/next_media_gateway.dart';
import 'package:eypa/domain/models/download_request.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/media_fixture.dart';
import '../support/next_fixture.dart';

void main() {
  test(
    'download grants request POST /api/v1/media/{id}/grants with purpose=DOWNLOAD and articleId',
    () async {
      final fixture = NextFixture((request) {
        if (request.url.path == '/api/v1/media/session') {
          return jsonResponse(
            null,
            headers: {
              'set-cookie':
                  'euframe_media=initial-session; Path=/; Max-Age=600; Secure; HttpOnly',
            },
          );
        }
        expect(request.url.path, '/api/v1/media/71/grants');
        expect(request.method, 'POST');
        expect(request.headers['Authorization'], 'Bearer access-first');
        expect(request.headers['Cookie'], 'euframe_media=initial-session');
        expect(jsonDecode(request.body), {
          'purpose': 'DOWNLOAD',
          'articleId': 42,
        });
        return jsonResponse(
          {
            'data': {
              'url':
                  '/api/v1/media/71/content?disposition=attachment&articleId=42',
              'expiresAt': DateTime.now()
                  .toUtc()
                  .add(const Duration(minutes: 1))
                  .toIso8601String(),
              'credentials': 'include',
              'headers': {'Authorization': 'Bearer scoped-download-ticket'},
            },
          },
          headers: {
            'set-cookie':
                'euframe_media=rotated-session; Path=/; Max-Age=600; Secure; HttpOnly',
          },
        );
      });
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final gateway = NextMediaGateway(fixture.client);
      addTearDown(gateway.dispose);
      final grant = await gateway.grant(
        const DownloadRequest(
          source: 'eypa-asset:71',
          name: 'file',
          articleId: 42,
        ),
        fixture.session.token,
      );
      expect(grant.headers['Cookie'], 'euframe_media=rotated-session');
      expect(grant.headers['Authorization'], 'Bearer scoped-download-ticket');
      expect(grant.headers['Referer'], 'https://next.example/');
      expect(grant.headers.containsKey('Sec-Fetch-Site'), isFalse);
      expect(
        fixture.requests.where(
          (request) => request.url.path == '/api/v1/media/71/grants',
        ),
        hasLength(1),
      );
    },
  );

  test(
    'literature ebook export grant resolves /api/v1/content/articles/{id}/export with auth headers',
    () async {
      final fixture = NextFixture((_) => {});
      addTearDown(fixture.dispose);
      await fixture.session.login('first', 'password');
      final gateway = NextMediaGateway(fixture.client);
      addTearDown(gateway.dispose);

      final grant = await gateway.grant(
        const DownloadRequest(
          source: 'eypa-ebook:42:EPUB',
          name: '坎特洛特纪事.epub',
          articleId: 42,
        ),
        fixture.session.token,
      );
      expect(
        grant.uri.toString(),
        'https://next.example/api/v1/content/articles/42/export?format=EPUB',
      );
      expect(grant.headers['Authorization'], 'Bearer access-first');
      expect(grant.headers['Origin'], 'https://next.example');
      expect(grant.headers['Referer'], 'https://next.example/');
    },
  );
}
