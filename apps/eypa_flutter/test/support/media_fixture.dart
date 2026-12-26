import 'dart:convert';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/media/media_gateway.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'account_fixture.dart';
export 'account_fixture.dart';

class MediaFixture {
  MediaFixture() {
    api = ApiClient(
      baseUri: Uri.parse('https://site.example/'),
      client: MockClient((request) async => jsonResponse({})),
    );
    session = Session(AccountFixture(), MemoryTokenStore());
    edge = MockClient((request) async {
      edgeRequests.add(request);
      gets++;
      if (getHandler != null) return getHandler!(request);
      return http.Response.bytes(
        [1, 2, 3],
        200,
        headers: {'content-type': 'image/png'},
      );
    });
    access = MediaAccessCoordinator(
      _MediaGateway(this),
      session,
      transport: edge,
      monotonicNow: () => elapsed,
    );
  }
  static const source = 'https://media.example/uploads/2026/sample.mp4';
  late final ApiClient api;
  late final Session session;
  late final MockClient edge;
  late final MediaAccessCoordinator access;
  final edgeRequests = <http.Request>[];
  int grants = 0, gets = 0;
  bool denied = false;
  Duration elapsed = Duration.zero;
  Future<void>? grantGate;
  Future<http.Response> Function(http.Request)? getHandler;
  void dispose() {
    access.dispose();
    session.dispose();
    api.close();
  }
}

class _MediaGateway implements MediaGateway {
  _MediaGateway(this.fixture);
  final MediaFixture fixture;
  @override
  String keyFor(String source) => source;
  @override
  Future<MediaGrant> preview(String source, String credential) async {
    fixture.grants++;
    await fixture.grantGate;
    if (fixture.denied) throw const ApiException('denied', statusCode: 403);
    return MediaGrant(Uri.parse(source), const {
      'Cookie': 'lease=ok',
    }, const Duration(seconds: 120));
  }

  @override
  void clear() {}
  @override
  void dispose() {}
}

http.Response jsonResponse(
  Object? value, {
  int status = 200,
  Map<String, String> headers = const {},
}) => http.Response(
  status == 204 && value == null ? '' : jsonEncode(value),
  status,
  headers: {
    if (!(status == 204 && value == null))
      'content-type': 'application/json; charset=utf-8',
    ...headers,
  },
);
