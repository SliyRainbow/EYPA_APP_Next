import 'package:eypa/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('HTTP errors never echo sensitive server messages', () async {
    final api = ApiClient(
      client: MockClient(
        (request) async =>
            http.Response('{"message":"secret-must-not-display"}', 403),
      ),
    );
    addTearDown(api.close);
    await expectLater(
      api.get('/api/test'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          isNot(contains('secret-must-not-display')),
        ),
      ),
    );
  });
  test('requests do not follow redirects with credentials', () async {
    final api = ApiClient(
      client: MockClient((request) async {
        expect(request.followRedirects, isFalse);
        return http.Response('{"message":"redirect rejected"}', 302);
      }),
    );
    addTearDown(api.close);
    await expectLater(
      api.post('login', {'password': 'fixture'}),
      throwsA(isA<ApiException>()),
    );
  });
  test('bounded reader stops consuming immediately at the limit', () async {
    var consumed = 0;
    Stream<List<int>> bytes() async* {
      for (var i = 0; i < 10; i++) {
        consumed++;
        yield [1, 2, 3];
      }
    }

    await expectLater(readBounded(bytes(), 5), throwsA(isA<ApiException>()));
    expect(consumed, 2);
  });
  test('invalid JSON is a typed server error', () async {
    final api = ApiClient(
      client: MockClient((_) async => http.Response('invalid', 200)),
    );
    addTearDown(api.close);
    await expectLater(api.get('posts'), throwsA(isA<ApiException>()));
  });
}
