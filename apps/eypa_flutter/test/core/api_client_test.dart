import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:eypa/core/network/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

bool _isMainTestIsolate = false;

({Object? data, bool ranOnMainIsolate}) _decodeAndReportIsolate(
  Uint8List bytes,
) => (
  data: jsonDecode(utf8.decode(bytes)),
  ranOnMainIsolate: _isMainTestIsolate,
);

Uint8List _jsonBytesOfLength(int targetBytes) {
  const prefix = '{"pad":"';
  const suffix = '"}';
  final padLength = targetBytes - prefix.length - suffix.length;
  assert(padLength >= 0);
  final bytes = Uint8List.fromList(
    utf8.encode('$prefix${'a' * padLength}$suffix'),
  );
  assert(bytes.length == targetBytes);
  return bytes;
}

Uint8List _buildLargePayloadBytes({int items = 3500}) {
  final list = List<Map<String, Object>>.generate(
    items,
    (index) => {
      'id': index,
      'timeSec': index * 0.25,
      'text': 'danmaku-item-$index-padding-content-for-realistic-size',
      'color': '#ffffff',
      'mode': 'scroll',
    },
  );
  return Uint8List.fromList(utf8.encode(jsonEncode({'items': list})));
}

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

  group('size-thresholded JSON decoding', () {
    test(
      'runJsonDecode runs inline below threshold and on background isolate at/above threshold',
      () async {
        _isMainTestIsolate = true;
        addTearDown(() => _isMainTestIsolate = false);

        final belowThreshold = _jsonBytesOfLength(
          defaultJsonDecodeIsolateThreshold - 1,
        );
        final inlineResult = await runJsonDecode(
          belowThreshold,
          _decodeAndReportIsolate,
        );
        expect(inlineResult.ranOnMainIsolate, isTrue);
        expect((inlineResult.data as Map)['pad'], isA<String>());

        final atThreshold = _jsonBytesOfLength(
          defaultJsonDecodeIsolateThreshold,
        );
        final offloadedResult = await runJsonDecode(
          atThreshold,
          _decodeAndReportIsolate,
        );
        expect(offloadedResult.ranOnMainIsolate, isFalse);
        expect((offloadedResult.data as Map)['pad'], isA<String>());
      },
    );

    test(
      'ApiClient.exchange decodes small payloads inline and offloads large payloads off the main isolate',
      () async {
        Future<bool> exchangeYieldedBeforeCompletion(Uint8List payload) async {
          final streamController = StreamController<List<int>>();
          final api = ApiClient(
            client: MockClient.streaming(
              (request, bodyStream) async =>
                  http.StreamedResponse(streamController.stream, 200),
            ),
          );
          addTearDown(api.close);

          var exchangeCompleted = false;
          var timerRanBeforeExchangeCompleted = false;
          final timerDone = Completer<void>();

          final responseFuture = api.exchange('GET', '/api/test').then((res) {
            exchangeCompleted = true;
            return res;
          });

          // Allow MockClient.streaming to subscribe to the response stream.
          await Future<void>.delayed(Duration.zero);

          streamController.add(payload);
          unawaited(streamController.close());
          Timer.run(() {
            timerRanBeforeExchangeCompleted = !exchangeCompleted;
            timerDone.complete();
          });

          final response = await responseFuture;
          await timerDone.future;
          expect((response.data as Map)['pad'], isA<String>());
          return timerRanBeforeExchangeCompleted;
        }

        final smallPayload = _jsonBytesOfLength(
          defaultJsonDecodeIsolateThreshold - 1,
        );
        expect(
          await exchangeYieldedBeforeCompletion(smallPayload),
          isFalse,
          reason: 'Payloads below 16 KiB should decode synchronously inline',
        );

        final largePayload = _jsonBytesOfLength(
          defaultJsonDecodeIsolateThreshold,
        );
        expect(
          await exchangeYieldedBeforeCompletion(largePayload),
          isTrue,
          reason:
              'Payloads at or above 16 KiB must offload off the main isolate',
        );
      },
    );

    test(
      'malformed JSON and UTF-8 on 2xx throw invalid-data ApiException on both inline and offloaded paths',
      () async {
        final cases = <(String, Uint8List)>[
          (
            'inline malformed JSON',
            Uint8List.fromList(utf8.encode('{"secret":"never-leak"')),
          ),
          (
            'offloaded malformed JSON',
            Uint8List.fromList(
              utf8.encode(
                '{"secret":"never-leak"${' ' * defaultJsonDecodeIsolateThreshold}',
              ),
            ),
          ),
          ('inline malformed UTF-8', Uint8List.fromList([0xff, 0xfe, 0xfd])),
          (
            'offloaded malformed UTF-8',
            Uint8List.fromList([
              ...List<int>.filled(defaultJsonDecodeIsolateThreshold, 0x20),
              0xff,
              0xfe,
            ]),
          ),
        ];

        for (final (label, payload) in cases) {
          final api = ApiClient(
            client: MockClient((_) async => http.Response.bytes(payload, 200)),
          );
          addTearDown(api.close);

          await expectLater(
            api.exchange('GET', '/api/test'),
            throwsA(
              isA<ApiException>()
                  .having((e) => e.message, 'message', '服务器返回了无效数据')
                  .having((e) => e.statusCode, 'statusCode', 200)
                  .having(
                    (e) => e.message,
                    'no payload leak',
                    isNot(contains('never-leak')),
                  ),
            ),
            reason: label,
          );
        }
      },
    );

    test(
      'malformed JSON and UTF-8 on non-2xx pass null to decodeError or fall back to apiStatusError on both paths',
      () async {
        final payloads = <(String, Uint8List)>[
          (
            'inline malformed JSON',
            Uint8List.fromList(utf8.encode('{"secret":"never-leak"')),
          ),
          (
            'offloaded malformed JSON',
            Uint8List.fromList(
              utf8.encode(
                '{"secret":"never-leak"${' ' * defaultJsonDecodeIsolateThreshold}',
              ),
            ),
          ),
          ('inline malformed UTF-8', Uint8List.fromList([0xff, 0xfe, 0xfd])),
          (
            'offloaded malformed UTF-8',
            Uint8List.fromList([
              ...List<int>.filled(defaultJsonDecodeIsolateThreshold, 0x20),
              0xff,
              0xfe,
            ]),
          ),
        ];

        for (final (label, payload) in payloads) {
          final api = ApiClient(
            client: MockClient((_) async => http.Response.bytes(payload, 502)),
          );
          addTearDown(api.close);

          dynamic receivedData = const Object();
          int? receivedStatus;
          await expectLater(
            api.exchange(
              'GET',
              '/api/test',
              decodeError: (statusCode, data) {
                receivedStatus = statusCode;
                receivedData = data;
                return ApiException('custom-error', statusCode: statusCode);
              },
            ),
            throwsA(
              isA<ApiException>()
                  .having((e) => e.message, 'message', 'custom-error')
                  .having((e) => e.statusCode, 'statusCode', 502),
            ),
            reason: '$label with decodeError',
          );
          expect(receivedStatus, 502, reason: label);
          expect(receivedData, isNull, reason: label);

          await expectLater(
            api.exchange('GET', '/api/test'),
            throwsA(
              isA<ApiException>()
                  .having(
                    (e) => e.message,
                    'message',
                    apiStatusError(502).message,
                  )
                  .having((e) => e.statusCode, 'statusCode', 502)
                  .having(
                    (e) => e.message,
                    'no payload leak',
                    isNot(contains('never-leak')),
                  ),
            ),
            reason: '$label fallback to apiStatusError',
          );
        }
      },
    );

    test(
      'valid JSON on non-2xx passes decoded payload to decodeError on both inline and offloaded paths',
      () async {
        for (final size in [
          defaultJsonDecodeIsolateThreshold - 1,
          defaultJsonDecodeIsolateThreshold,
        ]) {
          final payload = _jsonBytesOfLength(size);
          final api = ApiClient(
            client: MockClient((_) async => http.Response.bytes(payload, 422)),
          );
          addTearDown(api.close);

          dynamic receivedData;
          await expectLater(
            api.exchange(
              'GET',
              '/api/test',
              decodeError: (statusCode, data) {
                receivedData = data;
                return ApiException(
                  'decoded-$statusCode',
                  statusCode: statusCode,
                );
              },
            ),
            throwsA(
              isA<ApiException>()
                  .having((e) => e.message, 'message', 'decoded-422')
                  .having((e) => e.statusCode, 'statusCode', 422),
            ),
          );
          expect((receivedData as Map)['pad'], isA<String>());
        }
      },
    );

    test(
      'before/after benchmark: offloading multi-hundred-KiB JSON removes main-isolate decode blocking',
      () async {
        final payload = _buildLargePayloadBytes();
        expect(payload.length, greaterThan(400 * 1024));

        // Warm up JIT / decoder once.
        jsonDecode(utf8.decode(payload));
        await decodeJsonBytes(payload);

        // Before: synchronous inline decode blocks the main isolate for the
        // full UTF-8 + JSON parse duration.
        final beforeWatch = Stopwatch()..start();
        final inlineDecoded = jsonDecode(utf8.decode(payload)) as Map;
        beforeWatch.stop();
        final beforeBlockingUs = beforeWatch.elapsedMicroseconds;

        // After: offloaded ApiClient.exchange keeps the main isolate free to
        // service event-loop turns while the background isolate decodes.
        final streamController = StreamController<List<int>>();
        final api = ApiClient(
          client: MockClient.streaming(
            (request, bodyStream) async =>
                http.StreamedResponse(streamController.stream, 200),
          ),
        );
        addTearDown(api.close);

        var exchangeDone = false;
        final responseFuture = api.exchange('GET', '/api/danmaku').then((res) {
          exchangeDone = true;
          return res;
        });
        await Future<void>.delayed(Duration.zero);

        final dispatchWatch = Stopwatch()..start();
        streamController.add(payload);
        unawaited(streamController.close());
        dispatchWatch.stop();
        final afterDispatchUs = dispatchWatch.elapsedMicroseconds;

        var mainIsolateTicksDuringDecode = 0;
        while (!exchangeDone) {
          await Future<void>.delayed(Duration.zero);
          if (!exchangeDone) {
            mainIsolateTicksDuringDecode++;
          }
        }

        final offloadedResponse = await responseFuture;
        final offloadedDecoded = offloadedResponse.data as Map;

        expect(
          (offloadedDecoded['items'] as List).length,
          (inlineDecoded['items'] as List).length,
        );
        expect(
          mainIsolateTicksDuringDecode,
          greaterThan(0),
          reason:
              'Main isolate event loop must remain responsive during offloaded decode '
              '(before inline block: ${beforeBlockingUs}us, after sync dispatch: ${afterDispatchUs}us)',
        );
        expect(
          afterDispatchUs,
          lessThan(beforeBlockingUs),
          reason:
              'Offloaded main-isolate dispatch (${afterDispatchUs}us) should be '
              'less than synchronous inline decode (${beforeBlockingUs}us)',
        );
      },
    );
  });

  group('putAuthorizedBytes direct upload', () {
    test(
      'returns ETag header case-insensitively and strips forbidden headers',
      () async {
        Map<String, String>? sentHeaders;
        final api = ApiClient(
          client: MockClient((request) async {
            expect(request.method, 'PUT');
            expect(request.followRedirects, isFalse);
            sentHeaders = Map<String, String>.from(request.headers);
            return http.Response('', 200, headers: {'ETag': ' "abc-123" '});
          }),
        );
        addTearDown(api.close);

        final eTag = await api.putAuthorizedBytes(
          Uri.parse('https://storage.example/object/part-1'),
          Uint8List.fromList(const [1, 2, 3, 4]),
          headers: const {
            'Authorization': 'Bearer secret',
            'Cookie': 'sid=secret',
            'Content-Length': '999',
            'Host': 'evil.example',
            'X-EUFrame-CSRF': '1',
            'x-amz-meta-part': '1',
          },
        );

        expect(eTag, '"abc-123"');
        expect(sentHeaders, isNotNull);
        final lowerKeys = sentHeaders!.keys.map((k) => k.toLowerCase()).toSet();
        expect(lowerKeys, isNot(contains('authorization')));
        expect(lowerKeys, isNot(contains('cookie')));
        expect(lowerKeys, isNot(contains('content-length')));
        expect(lowerKeys, isNot(contains('host')));
        expect(lowerKeys, isNot(contains('x-euframe-csrf')));
        expect(sentHeaders!['x-amz-meta-part'], '1');
      },
    );

    test(
      'returns null when ETag is absent and rejects non-HTTPS or unsafe URIs',
      () async {
        final api = ApiClient(
          client: MockClient((_) async => http.Response('', 200)),
        );
        addTearDown(api.close);

        final eTag = await api.putAuthorizedBytes(
          Uri.parse('https://storage.example/object/part-2'),
          Uint8List.fromList(const [5, 6]),
        );
        expect(eTag, isNull);

        await expectLater(
          api.putAuthorizedBytes(
            Uri.parse('http://storage.example/insecure'),
            Uint8List.fromList(const [1]),
          ),
          throwsA(isA<ApiException>()),
        );
        await expectLater(
          api.putAuthorizedBytes(
            Uri.parse('https://user:pass@storage.example/object'),
            Uint8List.fromList(const [1]),
          ),
          throwsA(isA<ApiException>()),
        );
        await expectLater(
          api.putAuthorizedBytes(
            Uri.parse('https://storage.example/object#frag'),
            Uint8List.fromList(const [1]),
          ),
          throwsA(isA<ApiException>()),
        );
      },
    );
  });
}
