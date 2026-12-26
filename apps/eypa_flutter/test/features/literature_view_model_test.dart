import 'dart:async';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/literature.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import 'package:eypa/features/literature/literature_reader_view_model.dart';
import 'package:flutter_test/flutter_test.dart';
import '../support/account_fixture.dart';
import '../support/literature_fixture.dart';

void main() {
  late Session session;
  late LiteratureFixture source;
  setUp(() {
    session = Session(AccountFixture(), MemoryTokenStore());
    source = LiteratureFixture();
  });
  tearDown(() {
    source.clear();
    session.dispose();
  });
  test(
    'a single chapter is fetched and displayed separately, with an independent retry',
    () async {
      var fail = true;
      source.handler = (_, id) async {
        if (fail) throw const ApiException('服务暂不可用');
        return literatureChapter(id);
      };
      final book = literatureBook(single: true);
      final model = ResourceDetailViewModel(
        LiteratureResources(book),
        book,
        session,
        profiles: DemoProfileRepository(),
        literature: source,
      );
      addTearDown(model.dispose);
      await model.load();
      await Future<void>.delayed(Duration.zero);
      expect(model.error, isNull);
      expect(model.chapterError, '服务暂不可用');
      expect(model.resource.body, contains('作品简介'));
      fail = false;
      await model.loadInlineChapter();
      expect(model.inlineChapter!.body, contains('第一章的独立正文'));
      expect(model.chapterError, isNull);
    },
  );
  test(
    'multi-chapter detail does not download chapter bodies ahead of reading',
    () async {
      final book = literatureBook();
      final model = ResourceDetailViewModel(
        LiteratureResources(book),
        book,
        session,
        profiles: DemoProfileRepository(),
        literature: source,
      );
      addTearDown(model.dispose);
      await model.load();
      expect(source.reads, isEmpty);
      expect(model.inlineChapter, isNull);
    },
  );
  test(
    'chapter changes discard old HTML immediately and ignore out-of-order responses',
    () async {
      final first = Completer<LiteratureChapter>(),
          second = Completer<LiteratureChapter>();
      source.handler = (_, id) => id == 11 ? first.future : second.future;
      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        11,
        session,
      );
      addTearDown(model.dispose);
      final load = model.load();
      expect(identical(load, model.load()), isTrue);
      final newer = model.load(12);
      expect(model.chapter, isNull);
      second.complete(literatureChapter(12));
      await newer;
      first.complete(literatureChapter(11));
      await load;
      expect(model.chapter!.id, 12);
      expect(source.reads, [11, 12]);
    },
  );
  test(
    'failed navigation removes the preceding chapter, and retry reads only the selected chapter',
    () async {
      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        11,
        session,
      );
      addTearDown(model.dispose);
      await model.load();
      source.handler = (_, _) async => throw const ApiException(
        '此内容受分级限制',
        statusCode: 403,
        businessCode: 40331,
      );
      await model.load(12);
      expect(model.chapter, isNull);
      expect(model.error, contains('分级限制'));
      source.handler = null;
      await model.load();
      expect(model.chapter!.id, 12);
      expect(source.reads, [11, 12, 12]);
    },
  );
  test(
    'an identity transition clears both inline and reader content before old requests complete',
    () async {
      await session.login('first', 'fixture');
      final gate = Completer<LiteratureChapter>();
      source.handler = (_, _) => gate.future;
      final model = LiteratureReaderViewModel(
        source,
        literatureBook(),
        11,
        session,
      );
      addTearDown(model.dispose);
      final loading = model.load();
      final book = literatureBook(single: true);
      final detail = ResourceDetailViewModel(
        LiteratureResources(book),
        book,
        session,
        profiles: DemoProfileRepository(),
        literature: source,
      );
      addTearDown(detail.dispose);
      await detail.load();
      await session.logout();
      expect(model.chapter, isNull);
      expect(model.identityInvalid, isTrue);
      expect(detail.inlineChapter, isNull);
      gate.complete(literatureChapter(11));
      await loading;
      await Future<void>.delayed(Duration.zero);
      expect(model.chapter, isNull);
    },
  );
}
