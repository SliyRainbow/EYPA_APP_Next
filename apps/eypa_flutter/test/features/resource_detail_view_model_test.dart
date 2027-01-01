import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:eypa/core/auth/session.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/data/demo/memory_token_store.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/models/user_profile.dart';
import 'package:eypa/domain/models/page_slice.dart';
import 'package:eypa/domain/repositories/resource_repository.dart';
import 'package:eypa/features/playback/subtitle_parser.dart';
import 'package:eypa/features/resources/resource_detail_view_model.dart';
import '../support/account_fixture.dart';

class GatedProfiles extends DemoProfileRepository {
  final gets = <Completer<UserProfile>>[];
  final requestedIds = <int>[];
  final follow = Completer<bool>();
  int followCalls = 0;
  @override
  Future<UserProfile> get(int id) {
    requestedIds.add(id);
    final operation = Completer<UserProfile>();
    gets.add(operation);
    return operation.future;
  }

  @override
  Future<bool> setFollowing(int id, bool active) {
    followCalls++;
    return follow.future;
  }
}

class RelatedResources extends DemoResourceRepository {
  int authorReads = 0;
  int relatedReads = 0;
  @override
  Future<PageSlice<Resource>> authorPosts(
    int id,
    int page, {
    ResourceKind? type,
    AuthorWorkSort sort = AuthorWorkSort.latest,
    String? keyword,
  }) async {
    authorReads++;
    return PageSlice([], false);
  }

  @override
  Future<List<Resource>> related(Resource resource) async {
    relatedReads++;
    return [
      DemoResourceRepository.resources.first,
      for (var i = 0; i < 12; i++)
        Resource(
          id: i + 2,
          title: '作品$i',
          cover: '',
          author: '作者',
          authorId: i + 10,
          avatar: '',
          kind: ResourceKind.article,
        ),
    ];
  }
}

class GatedResourceRepo extends DemoResourceRepository
    implements ResourceReactionRepository {
  final detailGates = <Completer<Resource>>[];
  final reactionGates = <Completer<({bool liked, bool collected})>>[];
  final relatedGates = <Completer<List<Resource>>>[];

  @override
  Future<Resource> detail(int id) {
    final gate = Completer<Resource>();
    detailGates.add(gate);
    return gate.future;
  }

  @override
  Future<({bool liked, bool collected})> reactionStatus(int id) {
    final gate = Completer<({bool liked, bool collected})>();
    reactionGates.add(gate);
    return gate.future;
  }

  @override
  Future<List<Resource>> related(Resource resource) {
    final gate = Completer<List<Resource>>();
    relatedGates.add(gate);
    return gate.future;
  }
}

class RecordingUserCenter extends DemoUserCenterRepository {
  final recordedIds = <int>[];

  @override
  Future<void> recordHistory(int articleId) async {
    recordedIds.add(articleId);
  }
}

class DelayedResourceRepo extends DemoResourceRepository
    implements ResourceReactionRepository {
  DelayedResourceRepo(this.delay);

  final Duration delay;

  @override
  Future<Resource> detail(int id) async {
    await Future<void>.delayed(delay);
    return DemoResourceRepository.resources.first.copyWith(
      like: const LikeState(false, 42),
      isFavorited: false,
    );
  }

  @override
  Future<({bool liked, bool collected})> reactionStatus(int id) async {
    await Future<void>.delayed(delay);
    return (liked: true, collected: true);
  }

  @override
  Future<List<Resource>> related(Resource resource) async {
    await Future<void>.delayed(delay);
    return [
      Resource(
        id: 99,
        title: '相关推荐',
        cover: '',
        author: '作者',
        authorId: 2,
        avatar: '',
        kind: ResourceKind.article,
      ),
    ];
  }
}

void main() {
  test(
    'old author state and follow completion cannot cross an identity change',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('second', 'password');
      final profiles = GatedProfiles();
      final model = ResourceDetailViewModel(
        DemoResourceRepository(),
        DemoResourceRepository.resources.first,
        session,
        profiles: profiles,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });
      await model.load();
      profiles.gets.first.complete(const UserProfile(1, 'author', '', '', ''));
      await Future<void>.delayed(Duration.zero);
      final following = model.toggleFollow();
      expect(await model.toggleFollow(), isFalse);
      expect(profiles.followCalls, 1);
      await session.logout();
      await Future<void>.delayed(Duration.zero);
      profiles.follow.complete(true);
      expect(await following, isFalse);
      expect(model.following, isFalse);
      expect(model.followBusy, isFalse);
      expect(model.author, isNull);
      profiles.gets.last.complete(const UserProfile(1, 'author', '', '', ''));
      await Future<void>.delayed(Duration.zero);
      expect(model.following, isFalse);
    },
  );

  test(
    'related works are cross-author, exclude the current resource and remain bounded',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final resources = RelatedResources();
      final model = ResourceDetailViewModel(
        resources,
        DemoResourceRepository.resources.first,
        session,
        profiles: DemoProfileRepository(),
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });
      await model.load();
      await Future<void>.delayed(Duration.zero);
      expect(model.related, hasLength(6));
      expect(
        model.related.any((item) => item.id == model.resource.id),
        isFalse,
      );
      expect(resources.relatedReads, 1);
      expect(resources.authorReads, 0);
      model.selectEpisode(1);
      expect(resources.relatedReads, 1);
    },
  );

  test(
    'reactionStatus and related start before detail completes and early reaction merges safely',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final repo = GatedResourceRepo();
      final profiles = GatedProfiles();
      final userCenter = RecordingUserCenter();
      final summary = DemoResourceRepository.resources.first;
      final model = ResourceDetailViewModel(
        repo,
        summary,
        session,
        profiles: profiles,
        userCenter: userCenter,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();

      // Independent secondary reads must start before detail() resolves.
      expect(repo.detailGates, hasLength(1));
      expect(repo.reactionGates, hasLength(1));
      expect(repo.relatedGates, hasLength(1));
      expect(profiles.gets, hasLength(1));
      expect(profiles.requestedIds, [summary.authorId]);
      // Write side effects wait for detail().
      expect(userCenter.recordedIds, isEmpty);

      // Complete reactionStatus BEFORE detail() resolves.
      repo.reactionGates.single.complete((liked: true, collected: true));
      await Future<void>.delayed(Duration.zero);
      expect(model.reactionsPending, isFalse);

      // Complete detail() with fresh like count but default false reaction flags.
      repo.detailGates.single.complete(
        summary.copyWith(like: const LikeState(false, 42), isFavorited: false),
      );
      repo.relatedGates.single.complete([
        Resource(
          id: 99,
          title: '相关作品',
          cover: '',
          author: '作者',
          authorId: 2,
          avatar: '',
          kind: ResourceKind.article,
        ),
      ]);
      await loadFuture;
      await Future<void>.delayed(Duration.zero);

      expect(model.loading, isFalse);
      expect(model.error, isNull);
      expect(model.resource.isLiked, isTrue);
      expect(model.resource.isFavorited, isTrue);
      expect(model.resource.likes, 42);
      expect(model.canReact, isTrue);
      expect(model.related.map((item) => item.id), [99]);
      expect(userCenter.recordedIds, [summary.id]);
      expect(profiles.gets, hasLength(1));
    },
  );

  test(
    'late reactionStatus still updates detail and secondary errors stay isolated',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final repo = GatedResourceRepo();
      final summary = DemoResourceRepository.resources.first;
      final model = ResourceDetailViewModel(
        repo,
        summary,
        session,
        profiles: DemoProfileRepository(),
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();
      repo.detailGates.single.complete(
        summary.copyWith(like: const LikeState(false, 17), isFavorited: false),
      );
      repo.relatedGates.single.completeError(Exception('related offline'));
      await loadFuture;
      await Future<void>.delayed(Duration.zero);

      expect(model.error, isNull);
      expect(model.relatedError, isNotNull);

      repo.reactionGates.single.complete((liked: true, collected: false));
      await Future<void>.delayed(Duration.zero);
      expect(model.resource.isLiked, isTrue);
      expect(model.resource.isFavorited, isFalse);
      expect(model.resource.likes, 17);
    },
  );

  test(
    'detail failure skips recordHistory and identity change discards stale in-flight fetches',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final repo = GatedResourceRepo();
      final profiles = GatedProfiles();
      final userCenter = RecordingUserCenter();
      final summary = DemoResourceRepository.resources.first;
      final model = ResourceDetailViewModel(
        repo,
        summary,
        session,
        profiles: profiles,
        userCenter: userCenter,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final failedLoad = model.load();
      repo.detailGates.first.completeError(Exception('detail failed'));
      repo.reactionGates.first.completeError(Exception('reaction failed'));
      repo.relatedGates.first.complete(const []);
      await failedLoad;

      expect(model.error, isNotNull);
      expect(userCenter.recordedIds, isEmpty);
      expect(profiles.gets, hasLength(1));

      // Start a new load, then switch identity before any gate completes.
      final supersededLoad = model.load();
      final staleDetail = repo.detailGates.last;
      final staleReaction = repo.reactionGates.last;
      final staleRelated = repo.relatedGates.last;
      final staleAuthor = profiles.gets.last;

      await session.login('second', 'password');
      staleAuthor.complete(
        const UserProfile(1, '旧账号作者', '', '', '', isFollowing: true),
      );
      staleReaction.complete((liked: true, collected: true));
      staleRelated.complete([
        Resource(
          id: 500,
          title: '旧账号相关',
          cover: '',
          author: '作者',
          authorId: 2,
          avatar: '',
          kind: ResourceKind.article,
        ),
      ]);
      staleDetail.complete(
        summary.copyWith(like: const LikeState(false, 99), isFavorited: false),
      );
      await supersededLoad;
      await Future<void>.delayed(Duration.zero);

      expect(model.resource.isLiked, isFalse);
      expect(model.resource.isFavorited, isFalse);
      expect(model.related, isEmpty);
      expect(model.author, isNull);
      expect(model.following, isFalse);
    },
  );

  test(
    'parallelized detail, reactionStatus, and related complete in roughly one RTT',
    () async {
      const rtt = Duration(milliseconds: 120);
      final session = Session(AccountFixture(), MemoryTokenStore());
      await session.login('first', 'password');
      final model = ResourceDetailViewModel(
        DelayedResourceRepo(rtt),
        DemoResourceRepository.resources.first,
        session,
        profiles: DemoProfileRepository(),
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final ready = Completer<void>();
      void checkReady() {
        if (!ready.isCompleted &&
            !model.loading &&
            !model.reactionsPending &&
            model.related.isNotEmpty) {
          ready.complete();
        }
      }

      model.addListener(checkReady);
      final watch = Stopwatch()..start();
      await model.load();
      checkReady();
      await ready.future;
      watch.stop();
      model.removeListener(checkReady);

      expect(model.resource.isLiked, isTrue);
      expect(model.resource.isFavorited, isTrue);
      expect(model.resource.likes, 42);
      expect(model.related, hasLength(1));
      expect(watch.elapsedMilliseconds, lessThan(210));
    },
  );

  test(
    'video subtitles auto-select default track, preserve language or Off across episodes, cancel stale fetches, and surface non-blocking errors',
    () async {
      final repo = _SubtitleTestRepo();
      final session = Session(AccountFixture(), MemoryTokenStore());
      final summary = Resource(
        id: 88,
        title: '字幕测试视频',
        cover: '',
        author: '字幕组',
        authorId: 2,
        avatar: '',
        kind: ResourceKind.video,
      );
      final model = ResourceDetailViewModel(
        repo,
        summary,
        session,
        profiles: DemoProfileRepository(),
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      await model.load();
      // Auto-selects ep1 default track (id 102, zh-CN).
      expect(model.activeSubtitleTrackId, 102);
      expect(model.subtitleLoading, isTrue);

      repo.subtitleGates['eypa-asset:102']!.complete('''
WEBVTT

00:01.000 --> 00:03.000
你好世界
''');
      await Future<void>.delayed(Duration.zero);
      expect(model.subtitleLoading, isFalse);
      expect(model.subtitleCues, hasLength(1));
      expect(model.subtitleCues.single.text, '你好世界');
      expect(model.subtitleNotice, isNull);

      // Switch to English track (id 101) and adjust offset.
      final enSelect = model.selectSubtitleTrack(101);
      repo.subtitleGates['eypa-asset:101']!.complete('''
1
00:01,000 --> 00:03,000
Hello world
''');
      await enSelect;
      expect(model.activeSubtitleTrackId, 101);
      expect(model.subtitleCues.single.text, 'Hello world');

      model.setSubtitleOffset(const Duration(milliseconds: 500));
      expect(model.subtitleOffset, const Duration(milliseconds: 500));

      // Switch to episode 2 -> matches preferred language 'en' (id 201),
      // then switch back to episode 1 before ep2 fetch completes -> stale ep2 ignored.
      model.selectEpisode(1);
      expect(model.activeSubtitleTrackId, 201);
      final staleEp2Gate = repo.subtitleGates['eypa-asset:201']!;

      model.selectEpisode(0);
      expect(model.activeSubtitleTrackId, 101);
      staleEp2Gate.complete('''
WEBVTT

00:01.000 --> 00:03.000
Stale episode 2 caption
''');
      await Future<void>.delayed(Duration.zero);
      expect(
        model.subtitleCues.where((c) => c.text.contains('Stale')),
        isEmpty,
      );

      // Complete current ep1 fetch with an error -> non-blocking notice set.
      repo.subtitleGates['eypa-asset:101']!.completeError(Exception('boom'));
      await Future<void>.delayed(Duration.zero);
      expect(model.subtitleCues, isEmpty);
      expect(model.subtitleNotice, isNotNull);

      // Turning subtitles Off clears cues and stays Off on episode switch.
      await model.selectSubtitleTrack(null);
      expect(model.activeSubtitleTrackId, isNull);
      expect(model.subtitleCues, isEmpty);
      model.selectEpisode(1);
      expect(model.activeSubtitleTrackId, isNull);
    },
  );

  test(
    'video subtitles offload large (>16 KiB) tracks and discard stale parses when switching tracks mid-parse',
    () async {
      final repo = _SubtitleTestRepo();
      final session = Session(AccountFixture(), MemoryTokenStore());
      final summary = Resource(
        id: 89,
        title: '大字幕异步解析测试',
        cover: '',
        author: '字幕组',
        authorId: 2,
        avatar: '',
        kind: ResourceKind.video,
      );
      final parseGates = <String, Completer<List<SubtitleCue>>>{};
      final model = ResourceDetailViewModel(
        repo,
        summary,
        session,
        profiles: DemoProfileRepository(),
        parseSubtitle: (raw, {required format}) {
          final gate = parseGates[format];
          if (gate != null) return gate.future;
          return SubtitleParser.parseAsync(raw, format: format);
        },
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      // Hold the initial VTT parse mid-flight so we can switch tracks before it finishes.
      final staleVttParse = Completer<List<SubtitleCue>>();
      parseGates['VTT'] = staleVttParse;

      await model.load();
      expect(model.activeSubtitleTrackId, 102);
      expect(model.subtitleLoading, isTrue);

      repo.subtitleGates['eypa-asset:102']!.complete(
        'WEBVTT\n\n00:01.000 --> 00:03.000\nStale Chinese cue\n',
      );
      await Future<void>.delayed(Duration.zero);
      // Fetch finished, still awaiting background parse.
      expect(model.subtitleLoading, isTrue);
      expect(model.subtitleCues, isEmpty);

      // Build a >16 KiB SRT subtitle track and switch to it mid-parse.
      final largeSrtBuffer = StringBuffer();
      for (var i = 0; i < 400; i++) {
        final startSec = i * 2;
        final endSec = startSec + 1;
        final sh = (startSec ~/ 3600).toString().padLeft(2, '0');
        final sm = ((startSec % 3600) ~/ 60).toString().padLeft(2, '0');
        final ss = (startSec % 60).toString().padLeft(2, '0');
        final eh = (endSec ~/ 3600).toString().padLeft(2, '0');
        final em = ((endSec % 3600) ~/ 60).toString().padLeft(2, '0');
        final es = (endSec % 60).toString().padLeft(2, '0');
        largeSrtBuffer.writeln('${i + 1}');
        largeSrtBuffer.writeln('$sh:$sm:$ss,000 --> $eh:$em:$es,500');
        largeSrtBuffer.writeln('English large cue #$i payload text');
        largeSrtBuffer.writeln();
      }
      final largeSrt = largeSrtBuffer.toString();
      expect(
        largeSrt.length,
        greaterThan(SubtitleParser.defaultIsolateThreshold),
      );

      final switchFuture = model.selectSubtitleTrack(101);
      repo.subtitleGates['eypa-asset:101']!.complete(largeSrt);
      await switchFuture;

      expect(model.activeSubtitleTrackId, 101);
      expect(model.subtitleLoading, isFalse);
      expect(model.subtitleCues, hasLength(400));
      expect(
        model.subtitleCues.first.text,
        'English large cue #0 payload text',
      );
      expect(
        model.subtitleCues.last.text,
        'English large cue #399 payload text',
      );

      // Now complete the stale VTT parse -> must be discarded via _subtitleRevision.
      staleVttParse.complete(const [
        SubtitleCue(
          start: Duration(seconds: 1),
          end: Duration(seconds: 3),
          text: 'Stale Chinese cue',
        ),
      ]);
      await Future<void>.delayed(Duration.zero);

      expect(model.activeSubtitleTrackId, 101);
      expect(model.subtitleCues, hasLength(400));
      expect(
        model.subtitleCues.where((c) => c.text.contains('Stale')),
        isEmpty,
      );
    },
  );

  test(
    'live room updates notify only dedicated ValueListenables, deduplicate watchingCount, and reset cleanly across episodes and identity changes',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final repo = _LiveRoomTestRepo();
      final gateway = _MockVideoRoomGateway();
      final summary = Resource(
        id: 77,
        title: '直播间测试视频',
        cover: '',
        author: 'UP主',
        authorId: 3,
        avatar: '',
        kind: ResourceKind.video,
      );
      final model = ResourceDetailViewModel(
        repo,
        summary,
        session,
        profiles: DemoProfileRepository(),
        videoRoomGateway: gateway,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      await model.load();
      await Future<void>.delayed(Duration.zero);

      var vmNotifications = 0;
      var danmakuNotifications = 0;
      var enabledNotifications = 0;
      var watchingNotifications = 0;
      model.addListener(() => vmNotifications++);
      model.danmakuItemsListenable.addListener(() => danmakuNotifications++);
      model.danmakuEnabledListenable.addListener(() => enabledNotifications++);
      model.watchingCountListenable.addListener(() => watchingNotifications++);

      final ep1Room = gateway.sessionsByEpisode[101]!;
      expect(model.watchingCount, 12);
      expect(model.danmakuItems, hasLength(1));

      // 1. Live danmaku flush -> only danmakuItemsListenable fires.
      ep1Room.emitDanmaku(
        const VideoDanmakuItem(
          text: '实时弹幕1',
          timeSeconds: 5.0,
          messageId: 'live-1',
        ),
      );
      await pumpEventQueue();
      expect(vmNotifications, 0);
      expect(danmakuNotifications, 1);
      expect(model.danmakuItems.map((e) => e.messageId), ['hist-0', 'live-1']);

      // 2. Watching count stream -> deduplicates identical values automatically.
      ep1Room.emitWatching(25);
      await pumpEventQueue();
      expect(vmNotifications, 0);
      expect(watchingNotifications, 1);
      expect(model.watchingCount, 25);

      ep1Room.emitWatching(25);
      ep1Room.emitWatching(25);
      await pumpEventQueue();
      expect(vmNotifications, 0);
      expect(watchingNotifications, 1);

      ep1Room.emitWatching(31);
      await pumpEventQueue();
      expect(vmNotifications, 0);
      expect(watchingNotifications, 2);
      expect(model.watchingCount, 31);

      // 3. 120s window load -> only danmakuItemsListenable fires.
      model.updateDanmakuPosition(const Duration(seconds: 250));
      await pumpEventQueue();
      expect(vmNotifications, 0);
      expect(danmakuNotifications, 2);
      expect(model.danmakuItems.any((e) => e.messageId == 'hist-240'), isTrue);

      // 4. toggleDanmakuEnabled -> only danmakuEnabledListenable fires.
      model.toggleDanmakuEnabled();
      expect(vmNotifications, 0);
      expect(enabledNotifications, 1);
      expect(model.danmakuEnabled, isFalse);
      expect(model.danmakuEnabledListenable.value, isFalse);

      model.toggleDanmakuEnabled();
      expect(vmNotifications, 0);
      expect(enabledNotifications, 2);
      expect(model.danmakuEnabled, isTrue);

      // 5. Switch episode -> resets live room cleanly and ignores stale room events.
      model.selectEpisode(1);
      await Future<void>.delayed(Duration.zero);
      expect(ep1Room.disposed, isTrue);
      final ep2Room = gateway.sessionsByEpisode[102]!;
      expect(model.watchingCount, 7);

      // Stale event from ep1 room must not leak.
      ep1Room.emitWatching(999);
      ep1Room.emitDanmaku(
        const VideoDanmakuItem(
          text: '旧分P弹幕',
          timeSeconds: 1.0,
          messageId: 'stale-ep1',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(model.watchingCount, 7);
      expect(
        model.danmakuItems.where((e) => e.messageId == 'stale-ep1'),
        isEmpty,
      );

      // Identity change resets room and disposes ep2 session cleanly.
      await session.login('first', 'password');
      await Future<void>.delayed(Duration.zero);
      expect(ep2Room.disposed, isTrue);
    },
  );

  test(
    'prefetches author profile concurrently before detail completes without duplicating when authorId matches',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final repo = GatedResourceRepo();
      final profiles = GatedProfiles();
      final summary = DemoResourceRepository.resources.first;
      expect(summary.authorId, greaterThan(0));
      final model = ResourceDetailViewModel(
        repo,
        summary,
        session,
        profiles: profiles,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();

      // Author profile fetch must start immediately before detail() resolves.
      expect(repo.detailGates, hasLength(1));
      expect(profiles.gets, hasLength(1));
      expect(profiles.requestedIds, [summary.authorId]);

      // Complete author fetch BEFORE detail() resolves.
      profiles.gets.single.complete(
        UserProfile(
          summary.authorId,
          '并发作者',
          '',
          '',
          '',
          followers: 120,
          posts: 8,
          isFollowing: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(model.author?.name, '并发作者');
      expect(model.following, isTrue);
      expect(model.followers, 120);

      // Complete detail() with the same authorId -> must not re-fetch or reset.
      repo.detailGates.single.complete(summary);
      repo.relatedGates.single.complete(const []);
      await loadFuture;
      await Future<void>.delayed(Duration.zero);

      expect(profiles.gets, hasLength(1));
      expect(profiles.requestedIds, [summary.authorId]);
      expect(model.author?.name, '并发作者');
      expect(model.following, isTrue);
    },
  );

  test(
    'deep link stub with initialAuthorId == 0 waits for detail before loading author',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final repo = GatedResourceRepo();
      final profiles = GatedProfiles();
      final stub = Resource(
        id: 101,
        title: '',
        cover: '',
        author: '',
        authorId: 0,
        avatar: '',
        kind: ResourceKind.article,
      );
      final model = ResourceDetailViewModel(
        repo,
        stub,
        session,
        profiles: profiles,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();

      // No author fetch until detail() reveals a positive authorId.
      expect(repo.detailGates, hasLength(1));
      expect(profiles.gets, isEmpty);

      repo.detailGates.single.complete(
        Resource(
          id: 101,
          title: '深链文章',
          cover: '',
          author: '深链作者',
          authorId: 42,
          avatar: '',
          kind: ResourceKind.article,
        ),
      );
      repo.relatedGates.single.complete(const []);
      await loadFuture;

      expect(profiles.gets, hasLength(1));
      expect(profiles.requestedIds, [42]);

      profiles.gets.single.complete(
        const UserProfile(
          42,
          '深链作者',
          '',
          '',
          '',
          followers: 55,
          posts: 3,
          isFollowing: false,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      expect(model.author?.id, 42);
      expect(model.author?.name, '深链作者');
      expect(model.followers, 55);
    },
  );

  test(
    'reconciles author state when detail returns a different authorId and ignores late stale prefetch',
    () async {
      final session = Session(AccountFixture(), MemoryTokenStore());
      final repo = GatedResourceRepo();
      final profiles = GatedProfiles();
      final summary = Resource(
        id: 202,
        title: '摘要标题',
        cover: '',
        author: '旧作者',
        authorId: 10,
        avatar: '',
        kind: ResourceKind.article,
      );
      final model = ResourceDetailViewModel(
        repo,
        summary,
        session,
        profiles: profiles,
      );
      addTearDown(() {
        model.dispose();
        session.dispose();
      });

      final loadFuture = model.load();
      expect(profiles.requestedIds, [10]);
      final stalePrefetch = profiles.gets.single;

      // detail() returns a different authorId (20).
      repo.detailGates.single.complete(
        Resource(
          id: 202,
          title: '详情标题',
          cover: '',
          author: '新作者',
          authorId: 20,
          avatar: '',
          kind: ResourceKind.article,
        ),
      );
      repo.relatedGates.single.complete(const []);
      await loadFuture;

      expect(model.author, isNull);
      expect(model.following, isFalse);
      expect(profiles.requestedIds, [10, 20]);

      // Complete the new author fetch first, then complete the stale initial prefetch.
      profiles.gets.last.complete(
        const UserProfile(
          20,
          '新作者',
          '',
          '',
          '',
          followers: 88,
          posts: 5,
          isFollowing: true,
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(model.author?.id, 20);
      expect(model.following, isTrue);

      stalePrefetch.complete(
        const UserProfile(
          10,
          '旧作者',
          '',
          '',
          '',
          followers: 1,
          posts: 1,
          isFollowing: false,
        ),
      );
      await Future<void>.delayed(Duration.zero);

      // Late stale response must not overwrite the resolved author.
      expect(model.author?.id, 20);
      expect(model.author?.name, '新作者');
      expect(model.following, isTrue);
    },
  );
}

class _MockVideoRoomSession implements VideoEpisodeRoomSession {
  final _danmaku = StreamController<VideoDanmakuItem>.broadcast();
  final _watching = StreamController<int>.broadcast();
  bool disposed = false;

  @override
  Stream<VideoDanmakuItem> get danmakuStream => _danmaku.stream;

  @override
  Stream<int> get watchingStream => _watching.stream;

  void emitDanmaku(VideoDanmakuItem item) {
    if (!disposed) _danmaku.add(item);
  }

  void emitWatching(int count) {
    if (!disposed) _watching.add(count);
  }

  @override
  Future<void> sendDanmaku(VideoDanmakuItem item) async {
    emitDanmaku(item);
  }

  @override
  void dispose() {
    if (disposed) return;
    disposed = true;
    unawaited(_danmaku.close());
    unawaited(_watching.close());
  }
}

class _MockVideoRoomGateway implements VideoEpisodeRoomGateway {
  final Map<int, _MockVideoRoomSession> sessionsByEpisode = {};

  @override
  VideoEpisodeRoomSession connectEpisodeRoom(int episodeId) {
    final session = _MockVideoRoomSession();
    sessionsByEpisode[episodeId] = session;
    return session;
  }
}

class _LiveRoomTestRepo extends DemoResourceRepository {
  @override
  Future<Resource> detail(int id) async => Resource(
    id: id,
    title: '直播间测试视频',
    cover: '',
    author: 'UP主',
    authorId: 3,
    avatar: '',
    kind: ResourceKind.video,
    episodes: [
      Episode('第 1 集', 'https://media.example/ep1.mp4', id: 101),
      Episode('第 2 集', 'https://media.example/ep2.mp4', id: 102),
    ],
  );

  @override
  Future<int> fetchEpisodeWatching(int episodeId) async =>
      episodeId == 101 ? 12 : 7;

  @override
  Future<List<VideoDanmakuItem>> fetchEpisodeDanmaku(
    int episodeId, {
    int? fromMs,
    int? toMs,
  }) async {
    if ((fromMs ?? 0) >= 200000) {
      return const [
        VideoDanmakuItem(
          text: '窗口240s弹幕',
          timeSeconds: 245.0,
          messageId: 'hist-240',
        ),
      ];
    }
    return const [
      VideoDanmakuItem(text: '初始弹幕', timeSeconds: 2.0, messageId: 'hist-0'),
    ];
  }
}

class _SubtitleTestRepo extends DemoResourceRepository {
  final Map<String, Completer<String>> subtitleGates = {};

  @override
  Future<Resource> detail(int id) async => Resource(
    id: id,
    title: '字幕测试视频',
    cover: '',
    author: '字幕组',
    authorId: 2,
    avatar: '',
    kind: ResourceKind.video,
    episodes: [
      Episode(
        '第 1 集',
        'https://media.example/ep1.mp4',
        id: 1,
        subtitles: const [
          VideoSubtitleTrack(
            id: 102,
            languageTag: 'zh-CN',
            label: '中文',
            format: 'VTT',
            source: 'eypa-asset:102',
            isDefault: true,
          ),
          VideoSubtitleTrack(
            id: 101,
            languageTag: 'en',
            label: 'English',
            format: 'SRT',
            source: 'eypa-asset:101',
          ),
        ],
      ),
      Episode(
        '第 2 集',
        'https://media.example/ep2.mp4',
        id: 2,
        subtitles: const [
          VideoSubtitleTrack(
            id: 202,
            languageTag: 'zh-CN',
            label: '中文',
            format: 'VTT',
            source: 'eypa-asset:202',
            isDefault: true,
          ),
          VideoSubtitleTrack(
            id: 201,
            languageTag: 'en',
            label: 'English',
            format: 'VTT',
            source: 'eypa-asset:201',
          ),
        ],
      ),
    ],
  );

  @override
  Future<String> fetchSubtitleText(String source) {
    final gate = Completer<String>();
    subtitleGates[source] = gate;
    return gate.future;
  }
}
