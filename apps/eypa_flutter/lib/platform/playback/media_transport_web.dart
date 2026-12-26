import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/platform/playback/playback_source.dart';

MediaTransport createMediaTransport(
  MediaAccessCoordinator access,
  Session session,
) => _WebMediaTransport(access);

class _WebMediaTransport implements MediaTransport {
  _WebMediaTransport(this.access);
  final MediaAccessCoordinator access;
  @override
  Future<PlaybackSource> open(String source) async {
    final media = await access.authorize(source);
    if (media.protected) throw const ApiException('请在客户端播放此资源');
    return _WebPlaybackSource(media.uri);
  }

  @override
  Future<void> close() async {}
}

class _WebPlaybackSource implements PlaybackSource {
  _WebPlaybackSource(this.uri);
  @override
  final Uri uri;
  @override
  Future<void> close() async {}
}
