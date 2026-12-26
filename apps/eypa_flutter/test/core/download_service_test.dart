import 'dart:async';
import 'dart:typed_data';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/downloads/download_gateway.dart';
import 'package:eypa/core/downloads/download_service.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/download_request.dart';
import 'package:eypa/platform/files/file_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/account_fixture.dart';

class TestDocument implements WritableDocument {
  final chunks = <Uint8List>[];
  bool finished = false, aborted = false;
  Completer<void>? gate;
  final entered = Completer<void>();
  @override
  Future<void> write(Uint8List bytes) async {
    chunks.add(Uint8List.fromList(bytes));
    if (!entered.isCompleted) entered.complete();
    await gate?.future;
  }

  @override
  Future<void> finish() async {
    finished = true;
  }

  @override
  Future<void> abort() async {
    aborted = true;
  }
}

class TestFileStore implements FileStore {
  TestFileStore(this.document);
  final TestDocument? document;
  @override
  Future<WritableDocument?> create(String name) async => document;
}

class TestGrant implements DownloadGateway {
  int calls = 0;
  bool invalidUri = false;
  @override
  Future<DownloadGrant> grant(
    DownloadRequest resource,
    String credential,
  ) async {
    calls++;
    expect(credential, 'opaque.first.credential');
    return DownloadGrant(
      Uri.parse(
        '${invalidUri ? 'http' : 'https'}://download.example/download?ticket=one-use-fixture',
      ),
      const {'Cookie': 'euframe_media=fixture'},
    );
  }
}

class DownloadTransport extends http.BaseClient {
  DownloadTransport({this.fail = false, this.redirect = false});
  final bool fail, redirect;
  final requests = <http.BaseRequest>[];
  bool closed = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    expect(request.followRedirects, isFalse);
    expect(request.url.queryParameters['ticket'], 'one-use-fixture');
    expect(
      request.headers.values.any((v) => v.contains('opaque.first')),
      isFalse,
    );
    expect(request.url.path, '/download');
    expect(request.method, 'GET');
    expect(request.headers['Cookie'], 'euframe_media=fixture');
    return http.StreamedResponse(
      data(),
      redirect ? 302 : 200,
      contentLength: fail ? null : 160 * 1024,
      headers: redirect ? {'location': 'https://other.example'} : {},
    );
  }

  Stream<List<int>> data() async* {
    if (fail) {
      yield [1, 2, 3];
      throw http.ClientException('interrupted');
    }
    yield Uint8List(160 * 1024);
  }

  @override
  void close() {
    closed = true;
  }
}

Future<Session> signedIn() async {
  final session = Session(AccountFixture(), MemoryTokenStore());
  await session.login('first', 'password');
  return session;
}

const resource = DownloadRequest(
  source: 'https://media.example/uploads/file.zip',
  name: 'file.zip',
);

void main() {
  test('a cancelled picker consumes neither a grant nor a download', () async {
    final session = await signedIn(),
        transport = DownloadTransport(),
        grant = TestGrant();
    addTearDown(session.dispose);
    final service = DownloadService(
      gateway: grant,
      files: TestFileStore(null),
      session: session,
      clientFactory: () => transport,
    );
    expect(await service.save(resource, (_, _) {}), isFalse);
    expect(grant.calls, 0);
    expect(transport.requests, isEmpty);
  });
  test(
    'download is streamed into bounded chunks using one GET and a media-only cookie',
    () async {
      final session = await signedIn(),
          transport = DownloadTransport(),
          grant = TestGrant(),
          document = TestDocument();
      addTearDown(session.dispose);
      final service = DownloadService(
        gateway: grant,
        files: TestFileStore(document),
        session: session,
        clientFactory: () => transport,
      );
      expect(await service.save(resource, (_, _) {}), isTrue);
      expect(grant.calls, 1);
      expect(transport.requests, hasLength(1));
      expect(document.chunks.every((bytes) => bytes.length <= 65536), isTrue);
      expect(
        document.chunks.fold<int>(0, (total, part) => total + part.length),
        160 * 1024,
      );
      expect(document.finished, isTrue);
      expect(document.aborted, isFalse);
    },
  );
  test(
    'an interrupted download is not replayed and partial output is aborted',
    () async {
      final session = await signedIn(),
          transport = DownloadTransport(fail: true),
          grant = TestGrant(),
          document = TestDocument();
      addTearDown(session.dispose);
      final service = DownloadService(
        gateway: grant,
        files: TestFileStore(document),
        session: session,
        clientFactory: () => transport,
      );
      await expectLater(
        service.save(resource, (_, _) {}),
        throwsA(isA<ApiException>()),
      );
      expect(grant.calls, 1);
      expect(
        transport.requests.where((r) => r.url.path == '/download'),
        hasLength(1),
      );
      expect(document.aborted, isTrue);
      expect(document.finished, isFalse);
    },
  );
  test(
    'credential-bearing download redirects are rejected without following them',
    () async {
      final session = await signedIn(),
          transport = DownloadTransport(redirect: true),
          grant = TestGrant(),
          document = TestDocument();
      addTearDown(session.dispose);
      final service = DownloadService(
        gateway: grant,
        files: TestFileStore(document),
        session: session,
        clientFactory: () => transport,
      );
      await expectLater(
        service.save(resource, (_, _) {}),
        throwsA(isA<ApiException>()),
      );
      expect(transport.requests.map((r) => r.url.host).toSet(), {
        'download.example',
      });
      expect(document.aborted, isTrue);
    },
  );
  test('an insecure download URL fails before any transfer is sent', () async {
    final session = await signedIn(),
        transport = DownloadTransport(),
        grant = (TestGrant()..invalidUri = true),
        document = TestDocument();
    addTearDown(session.dispose);
    final service = DownloadService(
      gateway: grant,
      files: TestFileStore(document),
      session: session,
      clientFactory: () => transport,
    );
    await expectLater(
      service.save(resource, (_, _) {}),
      throwsA(isA<ApiException>()),
    );
    expect(grant.calls, 1);
    expect(transport.requests, isEmpty);
    expect(document.aborted, isTrue);
  });
  test(
    'logout cancels an active transfer and never publishes its partial file',
    () async {
      final session = await signedIn(),
          transport = DownloadTransport(),
          grant = TestGrant(),
          document = TestDocument();
      addTearDown(session.dispose);
      document.gate = Completer<void>();
      final service = DownloadService(
        gateway: grant,
        files: TestFileStore(document),
        session: session,
        clientFactory: () => transport,
      );
      final download = service.save(resource, (_, _) {});
      final checked = expectLater(download, throwsA(isA<ApiException>()));
      await document.entered.future;
      await session.logout();
      document.gate!.complete();
      await checked;
      expect(transport.closed, isTrue);
      expect(document.aborted, isTrue);
      expect(document.finished, isFalse);
      expect(grant.calls, 1);
    },
  );
  test(
    'suggested file names cannot contain traversal or Windows device names',
    () {
      expect(safeFileName('../file.zip'), isNot(contains('/')));
      expect(safeFileName('CON.txt'), 'EYPA-附件');
      expect(safeFileName('a' * 300), hasLength(180));
    },
  );
}
