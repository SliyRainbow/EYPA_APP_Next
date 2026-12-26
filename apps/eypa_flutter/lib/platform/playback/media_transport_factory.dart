import 'package:eypa/core/auth/session.dart';
import 'package:eypa/core/media/media_access_coordinator.dart';
import 'media_transport_web.dart'
    if (dart.library.io) 'media_transport_io.dart'
    as platform;
import 'package:eypa/platform/playback/playback_source.dart';

MediaTransport createMediaTransport(
  MediaAccessCoordinator access,
  Session session,
) => platform.createMediaTransport(access, session);
