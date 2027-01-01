import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/next/next_media_uploader.dart';
import 'package:eypa/domain/models/user_center.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import '../support/next_fixture.dart';

UploadableImage _makeImage(int byteSize, {String mimeType = 'image/jpeg'}) {
  final bytes = Uint8List(byteSize);
  for (var i = 0; i < byteSize; i++) {
    bytes[i] = i & 0xFF;
  }
  return UploadableImage(
    bytes: bytes,
    fileName: 'photo.jpg',
    mimeType: mimeType,
  );
}

int? _parsePartNumber(String path, String suffix) {
  final match = RegExp('/parts/([0-9]+)$suffix\$').firstMatch(path);
  return match == null ? null : int.tryParse(match.group(1)!);
}

void main() {
  group('NextMediaUploader concurrency and ordering', () {
    test(
      'DIRECT_MULTIPART executes concurrently up to maxConcurrency, preserves ascending ETag order on out-of-order completion, and emits monotonic progress',
      () async {
        const partSize = 1024;
        const totalParts = 6;
        final image = _makeImage(partSize * totalParts);
        var inFlightDirect = 0;
        var peakInFlightDirect = 0;
        final receivedChunks = <int, Uint8List>{};
        Map<String, dynamic>? completePayload;

        final fixture = NextFixture((request) async {
          final path = request.url.path;
          if (request.method == 'POST' && path == '/api/v1/media/uploads') {
            return {
              'sessionId': 'sess_direct_1',
              'strategy': 'DIRECT_MULTIPART',
              'partSize': partSize,
              'totalParts': totalParts,
              'maxConcurrency': 3,
              'status': 'CREATED',
            };
          }
          if (request.method == 'POST' &&
              path.startsWith('/api/v1/media/uploads/sess_direct_1/parts/') &&
              path.endsWith('/authorization')) {
            final part = _parsePartNumber(path, '/authorization')!;
            return {
              'url': 'https://storage.example/upload/part-$part',
              'method': 'PUT',
              'headers': {'x-amz-meta-part': '$part'},
            };
          }
          if (request.method == 'PUT' &&
              request.url.host == 'storage.example') {
            final part = int.parse(
              request.url.pathSegments.last.replaceFirst('part-', ''),
            );
            inFlightDirect++;
            if (inFlightDirect > peakInFlightDirect) {
              peakInFlightDirect = inFlightDirect;
            }
            try {
              // Force out-of-order completion: earlier parts take longer.
              final delayMs = (totalParts - part + 1) * 12;
              await Future<void>.delayed(Duration(milliseconds: delayMs));
              receivedChunks[part] = Uint8List.fromList(request.bodyBytes);
              return http.Response(
                '',
                200,
                headers: {'ETag': '"etag-part-$part"'},
              );
            } finally {
              inFlightDirect--;
            }
          }
          if (request.method == 'POST' &&
              path == '/api/v1/media/uploads/sess_direct_1/complete') {
            completePayload = jsonDecode(request.body) as Map<String, dynamic>;
            return {'status': 'COMPLETED', 'assetId': '9101'};
          }
          throw StateError(
            'Unexpected request: ${request.method} ${request.url}',
          );
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'secret');

        final progressEvents = <(int, int)>[];
        final uploader = NextMediaUploader(fixture.client);
        final url = await uploader.uploadPublicImage(
          image,
          onProgress: (completed, total) {
            progressEvents.add((completed, total));
          },
        );

        expect(url, '/api/v1/media/9101/content');
        // Regression guard: must not revert to serial execution.
        expect(peakInFlightDirect, 3);
        expect(receivedChunks.length, totalParts);
        for (var part = 1; part <= totalParts; part++) {
          final start = (part - 1) * partSize;
          expect(
            receivedChunks[part],
            image.bytes.sublist(start, start + partSize),
          );
        }

        // Verify strict ascending 1..totalParts order and preserved ETags.
        expect(completePayload, isNotNull);
        final parts = (completePayload!['parts'] as List)
            .cast<Map<String, dynamic>>();
        expect(parts, hasLength(totalParts));
        for (var i = 0; i < totalParts; i++) {
          final partNumber = i + 1;
          expect(parts[i]['partNumber'], partNumber);
          expect(parts[i]['byteSize'], partSize);
          expect(parts[i]['etag'], '"etag-part-$partNumber"');
        }

        // Verify strictly monotonic progress ending at total file size.
        expect(progressEvents, hasLength(totalParts));
        for (var i = 0; i < progressEvents.length; i++) {
          expect(progressEvents[i].$2, image.bytes.length);
          if (i > 0) {
            expect(
              progressEvents[i].$1,
              greaterThanOrEqualTo(progressEvents[i - 1].$1),
            );
          }
        }
        expect(progressEvents.last.$1, image.bytes.length);
      },
    );

    test(
      'PROXY_MULTIPART executes concurrently, respects fallback concurrency of 2, and preserves empty /complete body when no ETags are returned',
      () async {
        const partSize = 512;
        const totalParts = 5;
        final image = _makeImage(partSize * totalParts);
        var inFlight = 0;
        var peakInFlight = 0;
        String? completeBody;

        final fixture = NextFixture((request) async {
          final path = request.url.path;
          if (request.method == 'POST' && path == '/api/v1/media/uploads') {
            return {
              'sessionId': 'sess_proxy_1',
              'strategy': 'PROXY_MULTIPART',
              'partSize': partSize,
              'totalParts': totalParts,
              // Omit maxConcurrency to test proxy fallback (2).
              'status': 'CREATED',
            };
          }
          if (request.method == 'PUT' &&
              path.startsWith('/api/v1/media/uploads/sess_proxy_1/parts/')) {
            final part = _parsePartNumber(path, '')!;
            inFlight++;
            if (inFlight > peakInFlight) peakInFlight = inFlight;
            try {
              await Future<void>.delayed(const Duration(milliseconds: 25));
              return {'partNumber': part, 'byteSize': request.bodyBytes.length};
            } finally {
              inFlight--;
            }
          }
          if (request.method == 'POST' &&
              path == '/api/v1/media/uploads/sess_proxy_1/complete') {
            completeBody = request.body;
            return {'status': 'COMPLETED', 'assetId': '9102'};
          }
          throw StateError(
            'Unexpected request: ${request.method} ${request.url}',
          );
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'secret');

        final uploader = NextMediaUploader(fixture.client);
        final url = await uploader.uploadPublicImage(image);

        expect(url, '/api/v1/media/9102/content');
        expect(peakInFlight, 2);
        expect(completeBody, isEmpty);
      },
    );

    test(
      'clamps maxConcurrency above 4 to 4, defaults DIRECT_MULTIPART to 3 when non-positive, and strictly enforces maxConcurrency == 1',
      () async {
        Future<int> measurePeakConcurrency({
          required String strategy,
          required Object? maxConcurrency,
          int totalParts = 8,
        }) async {
          const partSize = 256;
          final image = _makeImage(partSize * totalParts);
          var inFlight = 0;
          var peak = 0;

          final fixture = NextFixture((request) async {
            final path = request.url.path;
            if (request.method == 'POST' && path == '/api/v1/media/uploads') {
              return {
                'sessionId': 'sess_clamp',
                'strategy': strategy,
                'partSize': partSize,
                'totalParts': totalParts,
                'maxConcurrency': ?maxConcurrency,
                'status': 'CREATED',
              };
            }
            if (request.method == 'POST' && path.endsWith('/authorization')) {
              final part = _parsePartNumber(path, '/authorization')!;
              return {
                'url': 'https://storage.example/clamp/part-$part',
                'method': 'PUT',
              };
            }
            if ((request.method == 'PUT' &&
                    request.url.host == 'storage.example') ||
                (request.method == 'PUT' &&
                    path.startsWith(
                      '/api/v1/media/uploads/sess_clamp/parts/',
                    ))) {
              inFlight++;
              if (inFlight > peak) peak = inFlight;
              try {
                await Future<void>.delayed(const Duration(milliseconds: 20));
                if (request.url.host == 'storage.example') {
                  return http.Response('', 200);
                }
                return {'ok': true};
              } finally {
                inFlight--;
              }
            }
            if (request.method == 'POST' && path.endsWith('/complete')) {
              return {'status': 'COMPLETED', 'assetId': '9103'};
            }
            throw StateError(
              'Unexpected request: ${request.method} ${request.url}',
            );
          });
          addTearDown(fixture.dispose);
          await fixture.session.login('first', 'secret');
          final uploader = NextMediaUploader(fixture.client);
          await uploader.uploadPublicImage(image);
          return peak;
        }

        // Clamped to 4 when server returns > 4.
        expect(
          await measurePeakConcurrency(
            strategy: 'DIRECT_MULTIPART',
            maxConcurrency: 12,
          ),
          4,
        );
        // Fallback to 3 for DIRECT_MULTIPART when non-positive or absent.
        expect(
          await measurePeakConcurrency(
            strategy: 'DIRECT_MULTIPART',
            maxConcurrency: 0,
          ),
          3,
        );
        expect(
          await measurePeakConcurrency(
            strategy: 'DIRECT_MULTIPART',
            maxConcurrency: null,
          ),
          3,
        );
        // Strictly serial when maxConcurrency == 1.
        expect(
          await measurePeakConcurrency(
            strategy: 'DIRECT_MULTIPART',
            maxConcurrency: 1,
            totalParts: 4,
          ),
          1,
        );
        expect(
          await measurePeakConcurrency(
            strategy: 'PROXY_MULTIPART',
            maxConcurrency: 1,
            totalParts: 4,
          ),
          1,
        );
      },
    );

    test(
      'fail-fast on part 2 error stops unscheduled parts, settles in-flight workers cleanly, and rethrows original ApiException',
      () async {
        const partSize = 256;
        const totalParts = 8;
        final image = _makeImage(partSize * totalParts);
        final startedParts = <int>[];
        var inFlight = 0;

        final fixture = NextFixture((request) async {
          final path = request.url.path;
          if (request.method == 'POST' && path == '/api/v1/media/uploads') {
            return {
              'sessionId': 'sess_fail',
              'strategy': 'PROXY_MULTIPART',
              'partSize': partSize,
              'totalParts': totalParts,
              'maxConcurrency': 3,
              'status': 'CREATED',
            };
          }
          if (request.method == 'PUT' &&
              path.startsWith('/api/v1/media/uploads/sess_fail/parts/')) {
            final part = _parsePartNumber(path, '')!;
            startedParts.add(part);
            inFlight++;
            try {
              if (part == 2) {
                await Future<void>.delayed(const Duration(milliseconds: 10));
                return http.Response(
                  jsonEncode({
                    'error': {
                      'code': 'media.part_failed',
                      'message': 'part 2 failed',
                    },
                  }),
                  502,
                );
              }
              await Future<void>.delayed(const Duration(milliseconds: 40));
              return {'partNumber': part, 'byteSize': request.bodyBytes.length};
            } finally {
              inFlight--;
            }
          }
          throw StateError(
            'Unexpected request: ${request.method} ${request.url}',
          );
        });
        addTearDown(fixture.dispose);
        await fixture.session.login('first', 'secret');

        final uploader = NextMediaUploader(fixture.client);
        await expectLater(
          uploader.uploadPublicImage(image),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'statusCode', 502),
          ),
        );

        // Only the initial 3 concurrent workers should have started parts 1..3.
        expect(startedParts, unorderedEquals([1, 2, 3]));
        // All in-flight sibling workers must have settled cleanly before throwing.
        expect(inFlight, 0);
      },
    );

    test(
      'stops scheduling new parts on caller cancellation and session generation change',
      () async {
        const partSize = 256;
        const totalParts = 6;
        final image = _makeImage(partSize * totalParts);

        // 1. Caller cancellation mid-transfer.
        var cancelled = false;
        final cancelStarted = <int>[];
        final cancelFixture = NextFixture((request) async {
          final path = request.url.path;
          if (request.method == 'POST' && path == '/api/v1/media/uploads') {
            return {
              'sessionId': 'sess_cancel',
              'strategy': 'PROXY_MULTIPART',
              'partSize': partSize,
              'totalParts': totalParts,
              'maxConcurrency': 2,
              'status': 'CREATED',
            };
          }
          if (request.method == 'PUT' &&
              path.startsWith('/api/v1/media/uploads/sess_cancel/parts/')) {
            final part = _parsePartNumber(path, '')!;
            cancelStarted.add(part);
            cancelled = true;
            await Future<void>.delayed(const Duration(milliseconds: 15));
            return {'partNumber': part};
          }
          throw StateError(
            'Unexpected request: ${request.method} ${request.url}',
          );
        });
        addTearDown(cancelFixture.dispose);
        await cancelFixture.session.login('first', 'secret');

        final cancelUploader = NextMediaUploader(cancelFixture.client);
        await expectLater(
          cancelUploader.uploadPublicImage(image, isCancelled: () => cancelled),
          throwsA(isA<ApiException>()),
        );
        expect(cancelStarted.length, lessThanOrEqualTo(2));

        // 2. Session generation change mid-transfer.
        final genStarted = <int>[];
        late NextFixture genFixture;
        genFixture = NextFixture((request) async {
          final path = request.url.path;
          if (request.method == 'POST' && path == '/api/v1/media/uploads') {
            return {
              'sessionId': 'sess_gen',
              'strategy': 'DIRECT_MULTIPART',
              'partSize': partSize,
              'totalParts': totalParts,
              'maxConcurrency': 2,
              'status': 'CREATED',
            };
          }
          if (request.method == 'POST' && path.endsWith('/authorization')) {
            final part = _parsePartNumber(path, '/authorization')!;
            genStarted.add(part);
            if (part == 1) {
              // Simulate account logout/switch while upload is in flight.
              unawaited(genFixture.session.logout());
            }
            await Future<void>.delayed(const Duration(milliseconds: 15));
            return {
              'url': 'https://storage.example/gen/part-$part',
              'method': 'PUT',
            };
          }
          if (request.method == 'PUT' &&
              request.url.host == 'storage.example') {
            await Future<void>.delayed(const Duration(milliseconds: 15));
            return http.Response('', 200);
          }
          throw StateError(
            'Unexpected request: ${request.method} ${request.url}',
          );
        });
        addTearDown(genFixture.dispose);
        await genFixture.session.login('first', 'secret');

        final genUploader = NextMediaUploader(genFixture.client);
        await expectLater(
          genUploader.uploadPublicImage(image),
          throwsA(
            isA<ApiException>().having((e) => e.message, 'message', '登录状态已改变'),
          ),
        );
        expect(genStarted.length, lessThanOrEqualTo(2));
      },
    );

    test(
      'benchmark: 12-part DIRECT_MULTIPART upload achieves >= 2.5x wall-clock speedup at maxConcurrency 3 vs 1',
      () async {
        const partSize = 1024;
        const totalParts = 12;
        const authDelay = Duration(milliseconds: 15);
        const putDelay = Duration(milliseconds: 25);
        final image = _makeImage(partSize * totalParts);

        Future<({Duration elapsed, int peakInFlight})> runBenchmark(
          int maxConcurrency,
        ) async {
          var inFlight = 0;
          var peak = 0;

          final fixture = NextFixture((request) async {
            final path = request.url.path;
            if (request.method == 'POST' && path == '/api/v1/media/uploads') {
              return {
                'sessionId': 'sess_bench_$maxConcurrency',
                'strategy': 'DIRECT_MULTIPART',
                'partSize': partSize,
                'totalParts': totalParts,
                'maxConcurrency': maxConcurrency,
                'status': 'CREATED',
              };
            }
            if (request.method == 'POST' && path.endsWith('/authorization')) {
              final part = _parsePartNumber(path, '/authorization')!;
              await Future<void>.delayed(authDelay);
              return {
                'url': 'https://storage.example/bench/part-$part',
                'method': 'PUT',
              };
            }
            if (request.method == 'PUT' &&
                request.url.host == 'storage.example') {
              final part = int.parse(
                request.url.pathSegments.last.replaceFirst('part-', ''),
              );
              inFlight++;
              if (inFlight > peak) peak = inFlight;
              try {
                await Future<void>.delayed(putDelay);
                return http.Response('', 200, headers: {'ETag': '"b-$part"'});
              } finally {
                inFlight--;
              }
            }
            if (request.method == 'POST' && path.endsWith('/complete')) {
              return {'status': 'COMPLETED', 'assetId': '9200'};
            }
            throw StateError(
              'Unexpected request: ${request.method} ${request.url}',
            );
          });
          addTearDown(fixture.dispose);
          await fixture.session.login('first', 'secret');

          final uploader = NextMediaUploader(fixture.client);
          final stopwatch = Stopwatch()..start();
          final url = await uploader.uploadPublicImage(image);
          stopwatch.stop();
          expect(url, '/api/v1/media/9200/content');
          return (elapsed: stopwatch.elapsed, peakInFlight: peak);
        }

        final serial = await runBenchmark(1);
        final concurrent = await runBenchmark(3);
        final speedup =
            serial.elapsed.inMicroseconds / concurrent.elapsed.inMicroseconds;

        expect(serial.peakInFlight, 1);
        expect(concurrent.peakInFlight, 3);
        expect(
          speedup,
          greaterThanOrEqualTo(2.5),
          reason:
              'Expected >= 2.5x speedup (serial=${serial.elapsed.inMilliseconds}ms, '
              'concurrent=${concurrent.elapsed.inMilliseconds}ms, '
              'speedup=${speedup.toStringAsFixed(2)}x)',
        );
      },
    );
  });
}
