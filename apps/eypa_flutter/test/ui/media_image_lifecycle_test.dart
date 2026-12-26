import 'dart:async';
import 'dart:io';
import 'package:eypa/core/media/media_image_cache.dart';
import 'package:eypa/design_system/components/media_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import '../support/media_fixture.dart';

void main() {
  testWidgets(
    'an image reload removed before its next frame handles a late transport cancellation',
    (tester) async {
      final fixture = MediaFixture();
      final cache = MediaImageCache(fixture.access, fixture.session);
      final reads = <Completer<http.Response>>[];
      fixture.getHandler = (_) {
        final read = Completer<http.Response>();
        reads.add(read);
        return read.future;
      };
      addTearDown(() {
        cache.dispose();
        fixture.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          home: MediaImage(
            source: 'https://media.example/uploads/cover.png',
            cache: cache,
          ),
        ),
      );
      await tester.pump();
      expect(reads, hasLength(1));
      // A new identity is watched, but no new download starts before a frame.
      await fixture.session.login('first', 'fixture');
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      expect(reads, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      for (final read in reads) {
        read.completeError(
          const SocketException('fixture transport cancelled'),
        );
      }
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );
}
