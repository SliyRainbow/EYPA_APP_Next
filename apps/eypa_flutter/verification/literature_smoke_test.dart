import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/data/next/next_account_repository.dart';
import 'package:eypa/data/next/next_client.dart';
import 'package:eypa/data/next/next_resource_repository.dart';
import 'package:eypa/data/next/next_literature_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import '../integration_test/support/public_literature.dart';

void main() {
  test(
    'NEXT public literature detail and independent chapter body',
    () async {
      final api = ApiClient();
      final session = Session(NextAccountRepository(api), MemoryTokenStore());
      final client = NextClient(api, session);
      final literature = NextLiteratureRepository(client);
      addTearDown(() {
        literature.clear();
        session.dispose();
        api.close();
      });
      final sample = await publicLiterature(
        NextResourceRepository(client),
        literature,
      );
      expect(sample.book.literature!.chapters, isNotEmpty);
      expect(sample.chapter.articleId, sample.book.id);
      expect(sample.chapter.body, isNotEmpty);
      // Public stable IDs and lengths only; no response HTML or transport grants.
      debugPrint(
        'Public literature: article ${sample.book.id}, chapter ${sample.chapter.id}, '
        '${sample.book.literature!.chapters.length} chapters, ${sample.chapter.body.length} HTML characters.',
      );
    },
    skip: !const bool.fromEnvironment('EYPA_LIVE_LITERATURE'),
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
